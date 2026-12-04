import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/permissions.dart';
import '../../data/repositories/settings_repository.dart' show AppSettings;
import '../../providers/providers.dart' show settingsProvider;
import '../../providers/connection_providers.dart';
import '../../providers/library_providers.dart' show permissionsProvider;
import '../library/folder_browser.dart';
import 'ambience_controller.dart' show AmbienceController, AmbienceException, ambienceExtensions;
import 'ambience_sbg.dart' show SbgSource;
import 'ambience_online.dart';
import 'ambience_phone.dart' show PhoneAmbienceFiles;
import 'ambience_remote.dart';
import 'ambience_view.dart';
import 'freesound.dart';
import '../player/local_session.dart' show LocalArt;

/// Ambience: this phone's own, or the other phone's while controlling it.
class AmbienceScreen extends ConsumerStatefulWidget {
  const AmbienceScreen({super.key, this.remote = false});

  final bool remote;

  @override
  ConsumerState<AmbienceScreen> createState() => _AmbienceScreenState();
}

class _AmbienceScreenState extends ConsumerState<AmbienceScreen> {
  RemoteAmbience? _remote;
  @override
  void initState() {
    super.initState();
    if (widget.remote) {
      final remote = _remote = RemoteAmbience(ref.read(controllerClientProvider));
      remote.refresh().catchError((Object _) {});
    }
  }

  final _freesound = FreesoundClient();

  /// Plays previews, beside whatever else is playing; made when first wanted.
  AudioPlayer? _preview;

  /// The owner's Freesound key: on this phone only, in no backup.
  static const _freesoundKey = 'freesound_key';

  AmbienceOnline get _online => AmbienceOnline(
        search: _freesound.search,
        fetch: (sound, take) async {
          final bytes = await _freesound.download(sound);
          final folder = await Directory.systemTemp.createTemp('rt_sound_');
          try {
            final file = File(p.join(folder.path, 'freesound-${sound.id}.mp3'));
            await file.writeAsBytes(bytes, flush: true);
            await take(file.path);
          } finally {
            await folder.delete(recursive: true).catchError((Object _) => folder);
          }
        },
        key: () async => (await SharedPreferences.getInstance()).getString(_freesoundKey) ?? '',
        setKey: (key) async => (await SharedPreferences.getInstance()).setString(_freesoundKey, key),
        play: (preview) async {
          // It takes no audio focus, so the sounds and the song go on.
          final player = _preview ??= AudioPlayer(handleInterruptions: false, handleAudioSessionActivation: false);
          await player.stop();
          await player.setUrl(preview.toString());
          await player.play();
        },
        stop: () async => _preview?.stop(),
        open: (page) => launchUrl(page, mode: LaunchMode.externalApplication),
      );

  @override
  void dispose() {
    _preview?.dispose();
    _remote?.dispose();
    super.dispose();
  }

  /// Our browser reads the storage itself, so it needs the music permission.
  Future<bool> _mayBrowse() async {
    final permissions = ref.read(permissionsProvider);
    if (await permissions.ensureMusicAccess() != PermissionOutcome.granted) {
      throw const AmbienceException('To add sounds, allow RemoteTunes to read music and audio in the phone\'s settings.');
    }
    return mounted;
  }

  /// One sound file, chosen in our own browser.
  Future<String?> _pickSoundFile() async {
    if (!await _mayBrowse() || !mounted) return null;
    return showFileBrowser(
      context,
      title: 'Choose a sound',
      extensions: ambienceExtensions,
      systemPicker: () async => (await FilePicker.platform.pickFiles(type: FileType.audio))?.files.singleOrNull?.path,
    );
  }

  /// One picture, chosen in our own browser. Android shows pictures only with All files access.
  Future<String?> _pickPicture() => showFileBrowser(
        context,
        title: 'Choose a picture',
        extensions: const {'jpg', 'jpeg', 'png', 'webp'},
        needsAllFiles: true,
        systemPicker: () async => (await FilePicker.platform.pickFiles(type: FileType.image))?.files.singleOrNull?.path,
      );

  /// A picture that comes with the app, copied out so it is handled like any picture picked.
  Future<String?> _presetPicture(String asset) async {
    try {
      final data = await rootBundle.load(asset);
      final folder = await Directory.systemTemp.createTemp('rt_background_');
      final file = File(p.join(folder.path, p.basename(asset)));
      await file.writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), flush: true);
      return file.path;
    } catch (_) {
      return null;
    }
  }

  /// A folder chosen in our own browser: the files in it (not those in folders inside it).
  Future<List<String>?> _pickFolder() async {
    if (!await _mayBrowse() || !mounted) return null;
    final folder = await showFolderBrowser(context, title: 'Import sounds', action: 'Import from this folder');
    if (folder == null) return null;
    return (await ref.read(folderSourceProvider).list(folder)).files;
  }

  /// SBG files chosen in our own browser: a folder (every .sbg file in it and in the folders inside it, filed by the
  /// folders: the first folder is the group, the one inside it how strong) or some files (filed under *Imported*).
  Future<List<SbgSource>?> _pickSbg(bool folder) async {
    if (!await _mayBrowse() || !mounted) return null;
    if (!folder) {
      final paths = await showFilesBrowser(
        context,
        title: 'Choose SBG files',
        extensions: const {'sbg'},
        needsAllFiles: true,
        systemPicker: () async {
          final r = await FilePicker.platform.pickFiles(type: FileType.any, allowMultiple: true);
          return [for (final f in r?.files ?? const <PlatformFile>[]) if (f.path != null && f.path!.toLowerCase().endsWith('.sbg')) f.path!];
        },
      );
      return paths == null ? null : [for (final path in paths) (path: path, group: 'Imported', strength: '')];
    }
    final root = await showFolderBrowser(
      context,
      title: 'Import SBG sessions',
      action: 'Import from this folder',
      showTypes: const {'sbg'},
      needsAllFiles: true,
    );
    if (root == null) return null;
    final source = ref.read(folderSourceProvider);
    final found = <SbgSource>[];
    Future<void> walk(String folder, int depth) async {
      if (found.length >= AmbienceController.maxSbg + 100 || depth > 6) return;
      final contents = await source.list(folder);
      for (final file in contents.files) {
        if (!file.toLowerCase().endsWith('.sbg')) continue;
        // The folders between the chosen one and the file: the group, then how strong.
        final rel = p.relative(p.dirname(file), from: root);
        final parts = rel == '.' ? const <String>[] : p.split(rel);
        found.add((
          path: file,
          group: parts.isEmpty ? p.basename(root) : parts[0],
          strength: parts.length >= 2 ? parts[1] : '',
        ));
      }
      for (final sub in contents.folders) {
        await walk(sub, depth + 1);
      }
    }

    await walk(root, 0);
    if (found.isEmpty) throw const AmbienceException('There are no .sbg files in that folder.');
    return found;
  }

  /// What the owner calls this screen (Settings).
  String get _name => ref.watch(settingsProvider).valueOrNull?.ambienceName ?? AppSettings.defaultAmbienceName;

  Widget _body() {
    final remote = _remote;
    if (remote != null) return AmbienceView(controls: remote, title: '$_name on the other phone');
    final core = ref.watch(playerCoreProvider);
    final ambience = core.valueOrNull?.ambience;
    if (ambience == null) {
      return Scaffold(
        appBar: AppBar(title: Text(_name)),
        body: core.hasError || core.hasValue
            ? Center(child: Text("$_name isn't available on this phone."))
            : const Center(child: CircularProgressIndicator()),
      );
    }
    ambience.load();
    return AmbienceView(
      controls: ambience,
      title: _name,
      owner: AmbienceOwner(
        rename: ambience.renameSound,
        organizer: ambience,
        pickSbg: _pickSbg,
        importSbg: ambience.importSbg,
        deleteSbg: ambience.deleteSbg,
        arrangeSbg: ambience.arrangeSbg,
        sbgNotes: ambience.sbgNotes,
        journeyStorage: switch (ambience.files) {
          final PhoneAmbienceFiles f => f,
          _ => null,
        },
        addTone: ambience.addTone,
        updateTone: ambience.updateTone,
        toneOf: ambience.toneOf,
        musicOptions: () => (together: ambience.playTogether, stopSong: ambience.stopPausesSong),
        setMusicOptions: ambience.setMusicOptions,
        musicArt: (size) => LocalArt(
            path: core.valueOrNull?.engine.state.localArtPath,
            url: core.valueOrNull?.engine.state.artUrl,
            size: size,
            radius: 20),
        listBanners: () => ambience.listBanners,
        setListBanners: ambience.setListBanners,
        pickFile: _pickSoundFile,
        addFile: ambience.addFile,
        addOwnSound: ambience.addOwnSound,
        removeFile: ambience.removeFile,
        setMaxVolume: ambience.setMaxVolume,
        pickFolder: _pickFolder,
        setIcon: ambience.setIcon,
        online: _online,
        creditOf: ambience.creditOf,
        setCredit: ambience.setCredit,
        setBoost: ambience.setBoost,
        schedule: () => ambience.schedule,
        setSchedule: ambience.setSchedule,
        nextStart: () => ambience.nextStart,
        night: true,
        banners: AmbienceBanners(
          of: (group) {
            final b = ambience.banner(group);
            return b == null ? null : (image: FileImage(File(b.imagePath)), sourcePath: b.sourcePath, framing: b.framing);
          },
          pick: _pickPicture,
          read: (path) => File(path).readAsBytes(),
          set: ambience.setBanner,
          remove: ambience.removeBanner,
          preset: _presetPicture,
        ),
        watchedFolder: () => ambience.watchedFolder,
        watchFolder: ambience.setWatchedFolder,
        checkFolder: () async {
          await ambience.load();
          final folder = ambience.watchedFolder;
          if (folder == null) return const [];
          return ambience.connectNew((await ref.read(folderSourceProvider).list(folder)).files);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) => _body();
}
