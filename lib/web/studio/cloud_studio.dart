/// The studio when it plays the Cloud Library in the browser: it reads the cloud settings kept in this browser, loads the
/// catalog from the bucket's public address and shows the studio over a [CloudPlayer]. Before the settings are there it
/// says what to do.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/cloud/cloud_config_store.dart';
import '../../features/cloud/cloud_models.dart';
import '../../features/cloud/cloud_pickers.dart';
import '../../features/cloud/cloud_settings_screen.dart';
import '../../core/utils/album_name.dart' show isRealAlbum;
import '../../features/cloud/cloud_song_edit.dart';
import '../../core/protocol/library_models.dart' show RemoteSong;
import '../../features/cloud/r2_client.dart' show R2Exception;
import '../../features/cloud/cloud_upload_ui.dart' show runCloudUpload;
import '../../features/cloud/cloud_web_upload.dart';
import 'browser_audio.dart';
import 'cloud_session.dart';
import 'local_access.dart';
import 'local_files.dart';
import 'studio_shell.dart';

/// The switch at the top: play the cloud songs here, or control the Player.
class StudioModeSwitch extends StatelessWidget {
  const StudioModeSwitch({super.key, required this.here, required this.onChanged, this.phoneAvailable = true});

  final bool here;
  final ValueChanged<bool> onChanged;

  /// False when there is no Player to control yet (the button then asks to connect).
  final bool phoneAvailable;

  @override
  Widget build(BuildContext context) => SegmentedButton<bool>(
        key: const Key('studio-mode'),
        showSelectedIcon: false,
        style: const ButtonStyle(visualDensity: VisualDensity.compact),
        segments: [
          const ButtonSegment(value: true, icon: Icon(Icons.cloud_rounded, size: 18), label: Text('Play here')),
          ButtonSegment(value: false, icon: const Icon(Icons.settings_remote_rounded, size: 18), label: Text(phoneAvailable ? 'Control phone' : 'Connect a phone')),
        ],
        selected: {here},
        onSelectionChanged: (s) => onChanged(s.first),
      );
}

class CloudStudio extends ConsumerStatefulWidget {
  const CloudStudio({super.key, required this.modeSwitch, this.actions = const [], this.audio});

  final Widget modeSwitch;
  final List<Widget> actions;

  /// What makes the sound (a test passes a fake).
  final BrowserAudio Function()? audio;

  @override
  ConsumerState<CloudStudio> createState() => _CloudStudioState();
}

class _CloudStudioState extends ConsumerState<CloudStudio> {
  CloudPlayer? _player;
  CloudConfig? _config;
  String? _error;
  bool _loading = true;

  // The offline side: songs picked from this computer, played through the same studio.
  late bool _local = ref.read(studioOfflineStartProvider) && _canLocal;
  CloudPlayer? _localPlayer;
  final _localFiles = <String, LocalSongFile>{}; // song id -> the file it came from
  CoverCache? _covers;
  List<SavedFolder> _saved = [];
  ({int done, int total})? _reading;

  @override
  void initState() {
    super.initState();
    _load();
    _initLocal();
  }

  /// Remembers which side the owner was on, and opens the folders remembered from last time if the browser still lets it.
  Future<void> _initLocal() async {
    final access = ref.read(localFolderAccessProvider);
    try {
      final saved = await access?.saved() ?? const <SavedFolder>[];
      if (!mounted) return;
      setState(() => _saved = saved);
      if (_local && access != null) {
        for (final f in saved) {
          final scan = await access.open(f, prompt: false);
          if (scan != null && mounted) await _ingest(scan.files);
        }
      }
    } catch (_) {}
  }

  void _setLocal(bool v) {
    setState(() => _local = v);
    ref.read(studioOfflineSaveProvider)(v);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      // Read again: the settings may have just been saved.
      final config = await ref.refresh(cloudConfigProvider.future);
      if (!mounted) return;
      _config = config;
      if (!config.canRead) {
        _drop();
        setState(() => _loading = false);
        return;
      }
      final catalog = await (await ref.read(cloudServiceProvider.future)).fetchCatalog();
      if (!mounted) return;
      final player = _player;
      if (player != null && player.config.publicUrl == config.publicUrl) {
        player.updateCatalog(catalog);
      } else {
        _drop();
        _player = CloudPlayer(config: config, catalog: catalog, audio: widget.audio?.call());
      }
    } catch (e) {
      if (mounted) _error = '$e';
    }
    if (mounted) setState(() => _loading = false);
  }

  void _drop() {
    _player?.dispose();
    _player = null;
  }

  /// Reads the tags and covers of [files] (a few at a time, with a count shown) and puts the songs in the offline studio.
  Future<void> _ingest(List<LocalSongFile> files) async {
    final known = {for (final f in _localFiles.values) f.key};
    final fresh = [for (final f in files) if (!known.contains(f.key)) f];
    if (fresh.isEmpty || !mounted) return;
    final covers = _covers ??= CoverCache(ref.read(localCoverUrlProvider));
    final have = _localPlayer?.catalog.songs.length ?? 0;
    setState(() => _reading = (done: 0, total: fresh.length));
    final lib = await readLocalLibrary(
      fresh,
      store: ref.read(localStoreProvider),
      covers: covers,
      start: have,
      progress: (d, t) {
        if (mounted && (d % 10 == 0 || d == t)) setState(() => _reading = (done: d, total: t));
      },
    );
    if (!mounted) return;
    _localFiles.addAll(lib.files);
    final player = _localPlayer;
    if (player == null) {
      _localPlayer = CloudPlayer(config: CloudConfig.local, catalog: lib.catalog, audio: widget.audio?.call());
    } else {
      player.updateCatalog(player.catalog.changed(add: lib.catalog.songs));
    }
    setState(() => _reading = null);
  }

  /// A folder (remembered for next time where the browser can) or songs from the computer.
  Future<void> _pickLocal({required bool folder}) async {
    final access = ref.read(localFolderAccessProvider);
    if (folder && access != null) {
      final scan = await access.pick();
      if (scan == null || !mounted) return;
      _saved = await access.saved();
      await _ingest(scan.files);
      return;
    }
    final pick = ref.read(localSongPickerProvider);
    if (pick == null) return;
    final files = await pick(folder: folder);
    if (files.isEmpty || !mounted) return;
    await _ingest(files);
  }

  Future<void> _openSaved(SavedFolder f) async {
    final scan = await ref.read(localFolderAccessProvider)?.open(f);
    if (!mounted) return;
    if (scan == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text("${f.name} couldn't be opened: it was not allowed, or the folder is gone.")));
      return;
    }
    await _ingest(scan.files);
  }

  Future<void> _forgetSaved(SavedFolder f) async {
    final access = ref.read(localFolderAccessProvider);
    await access?.forget(f);
    final saved = await access?.saved() ?? const <SavedFolder>[];
    if (mounted) setState(() => _saved = saved);
  }

  /// Changes a song's details and cover in the offline studio (the same window as online). It is kept in this browser, and the
  /// file on the computer is never touched.
  Future<void> _editLocal(RemoteSong row) async {
    final player = _localPlayer;
    if (player == null) return;
    final song = player.songOfId(row.id);
    if (song == null) return;
    final pick = ref.read(cloudCoverPickerProvider);
    final mates = isRealAlbum(song.album) ? [for (final x in player.catalog.songs) if (x.album == song.album && x.artist == song.artist) x] : [song];
    final edit = await showDialog<CloudSongEdit>(
      context: context,
      builder: (ctx) => CloudSongEditDialog(
        song: song,
        coverUrl: song.artKey == null ? null : CloudConfig.local.urlFor(song.artKey!),
        pickCover: pick == null ? null : () => pick(ctx),
        albumSongs: mates.length,
      ),
    );
    if (edit == null || !mounted) return;
    final store = ref.read(localStoreProvider);
    var catalog = player.catalog;
    String? art;
    final cover = edit.cover;
    if (cover != null) {
      final mime = pictureMime(cover);
      art = (_covers ??= CoverCache(ref.read(localCoverUrlProvider))).urlFor(cover, mime);
      for (final x in edit.wholeAlbum ? mates : [song]) {
        final file = _localFiles[x.id];
        if (file != null) await saveLocalCover(store, file.key, cover, mime);
      }
    }
    final file = _localFiles[song.id];
    final changed = edit.song.copyWith(artKey: edit.wholeAlbum || cover != null ? art : null);
    if (file != null) await saveLocalEdit(store, file.key, changed);
    catalog = catalog.withSong(changed);
    if (cover != null && edit.wholeAlbum) {
      for (final x in mates) {
        if (x.id != song.id) catalog = catalog.withSong(x.copyWith(artKey: art));
      }
    }
    if (!mounted) return;
    player.updateCatalog(catalog);
  }

  /// Sends a song of this computer up to the cloud with the details and cover it has here: the same review and upload as the
  /// online page (the file itself is read in slices, as it goes up).
  Future<void> _uploadLocal(RemoteSong row) async {
    final player = _localPlayer;
    final song = player?.songOfId(row.id);
    final file = song == null ? null : _localFiles[song.id];
    if (song == null || file == null) return;
    final read = file.read;
    final config = await ref.read(cloudConfigProvider.future);
    if (!mounted) return;
    Future<void> say(String title, String text) => showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(title: Text(title), content: Text(text), actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))]),
        );
    if (!config.canWrite) {
      await say('Set up uploading first', 'Uploading needs your Cloudflare R2 keys, saved in this browser only. Switch to Online and open the Cloud Library settings (the gear) to add them.');
      return;
    }
    if (read == null) {
      await say('This file cannot be uploaded', 'This browser did not let the page read the file, so it cannot go up.');
      return;
    }
    final service = await ref.read(cloudServiceProvider.future);
    var catalog = const CloudCatalog();
    String? note;
    try {
      catalog = await service.fetchCatalog();
    } on R2Exception catch (e) {
      note = 'Could not look at what is in the cloud (${e.message}) so duplicates are not checked.';
    }
    if (!mounted) return;
    final art = song.artKey == null ? null : _covers?.picture(song.artKey!);
    final picked = PickedFile(
      name: file.name,
      size: file.size,
      open: () async* {
        const slice = 4 * 1024 * 1024;
        for (var at = 0; at < file.size; at += slice) {
          yield await read(at, at + slice > file.size ? file.size : at + slice);
        }
      },
    );
    final candidate = localUploadCandidate(picked, song, catalog, art: art?.$1, artExt: art?.$2 == 'image/png' ? 'png' : 'jpg');
    final uploads = await showWebUploadReview(context, [candidate], cloudBytes: catalog.totalBytes);
    if (uploads == null || uploads.isEmpty || !mounted) return;
    await runCloudUpload(context, service, uploads, note: note);
  }

  /// Online (the Cloud Library) or offline (files from this computer). Only where the browser can pick files.
  Widget _sourceSwitch() => SegmentedButton<bool>(
        key: const Key('studio-source'),
        showSelectedIcon: false,
        style: const ButtonStyle(visualDensity: VisualDensity.compact),
        segments: const [
          ButtonSegment(value: false, icon: Icon(Icons.cloud_queue_rounded, size: 18), label: Text('Online')),
          ButtonSegment(value: true, icon: Icon(Icons.folder_open_rounded, size: 18), label: Text('Offline files')),
        ],
        selected: {_local},
        onSelectionChanged: (v) => _setLocal(v.first),
      );

  bool get _canLocal => ref.read(localSongPickerProvider) != null;

  @override
  void dispose() {
    _localPlayer?.dispose();
    _drop();
    super.dispose();
  }

  /// Songs from the computer go up to the cloud (the same steps as the Cloud Library page: pick, check, edit the details, upload),
  /// and the library is read again so they are in the lists.
  Future<void> _upload() async {
    await uploadPickedSongs(context, ref);
    if (mounted) await _load();
  }

  /// Changes a song's details and cover (the same window as on the phone). It needs the keys, saved in this browser.
  Future<void> _edit(RemoteSong row) async {
    final player = _player;
    final config = _config;
    if (player == null || config == null) return;
    final song = player.songOfId(row.id);
    if (song == null) return;
    if (!config.canWrite) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Set up editing first'),
          content: const Text('Changing a song needs your Cloudflare R2 keys, saved in this browser only. Open the Cloud settings (the gear) to add them.'),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
        ),
      );
      return;
    }
    final pick = ref.read(cloudCoverPickerProvider);
    // The other songs of its album (a song with no album has none): the cover can go to them too.
    final mates = isRealAlbum(song.album) ? [for (final x in player.catalog.songsOfAlbum(CloudAlbum(title: song.album, artist: song.artist, songs: 0))) x.id] : <String>[song.id];
    final edit = await showDialog<CloudSongEdit>(
      context: context,
      builder: (ctx) => CloudSongEditDialog(
        song: song,
        coverUrl: song.artKey == null ? null : config.urlFor(song.artKey!),
        pickCover: pick == null ? null : () => pick(ctx),
        albumSongs: mates.length,
      ),
    );
    if (edit == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    void said(String text) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 3)));
    try {
      final service = await ref.read(cloudServiceProvider.future);
      var next = await service.updateSong(edit.song);
      final cover = edit.cover;
      if (cover != null) next = await service.setCover(edit.wholeAlbum ? mates : [song.id], cover);
      if (!mounted) return;
      // The lists and the song playing show the change.
      player.updateCatalog(next);
      said('Saved.');
    } on R2Exception catch (e) {
      said(e.message);
    } catch (_) {
      said("That couldn't be saved. Try again.");
    }
  }

  Future<void> _settings() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const CloudSettingsScreen()));
    if (mounted) _load();
  }

  Widget _message(IconData icon, String text, List<Widget> buttons) => Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Row(children: [const Icon(Icons.graphic_eq_rounded), const SizedBox(width: 8), const Text('RemoteTunes Web'), const SizedBox(width: 16), widget.modeSwitch, if (_canLocal) ...[const SizedBox(width: 12), _sourceSwitch()]]),
              ),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(icon, size: 56),
                        const SizedBox(height: 16),
                        Text(text, key: const Key('cloud-studio-message'), textAlign: TextAlign.center),
                        const SizedBox(height: 20),
                        Wrap(spacing: 12, children: buttons),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );

  Widget _localBuild() {
    final reading = _reading;
    if (reading != null) {
      return _message(Icons.library_music_rounded, 'Reading your songs… ${reading.done} of ${reading.total}', [
        SizedBox(width: 260, child: LinearProgressIndicator(key: const Key('local-progress'), value: reading.total == 0 ? null : reading.done / reading.total)),
      ]);
    }
    final player = _localPlayer;
    if (player == null) {
      final remember = ref.read(localFolderAccessProvider) != null;
      return _message(
        Icons.folder_open_rounded,
        remember
            ? 'Play songs from this computer, with no cloud: open a folder (Artist/Album/Song works best). The folder is remembered for next time. Nothing is uploaded; the files stay where they are.'
            : 'Play songs from this computer, with no cloud: pick some songs or a whole folder (Artist/Album/Song works best). Nothing is uploaded; this browser cannot remember them, so they are forgotten when the page is closed.',
        [
          for (final f in _saved)
            InputChip(
              key: Key('local-saved-${f.id}'),
              avatar: const Icon(Icons.folder_rounded, size: 18),
              label: Text(f.name),
              onPressed: () => _openSaved(f),
              onDeleted: () => _forgetSaved(f),
              deleteButtonTooltipMessage: 'Forget this folder',
            ),
          FilledButton.icon(key: const Key('local-pick-folder'), onPressed: () => _pickLocal(folder: true), icon: const Icon(Icons.folder_open_rounded), label: const Text('Open a folder')),
          OutlinedButton.icon(key: const Key('local-pick-songs'), onPressed: () => _pickLocal(folder: false), icon: const Icon(Icons.audio_file_outlined), label: const Text('Pick songs')),
        ],
      );
    }
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) => StudioShell(
        key: ObjectKey(player.catalog),
        session: player,
        brand: 'RemoteTunes (offline files)',
        canEditPlaylists: false,
        onEdit: _editLocal,
        onUpload: _uploadLocal,
        modeSwitch: widget.modeSwitch,
        actions: [
          if (player.problem != null) Tooltip(message: player.problem!, child: const Icon(Icons.warning_amber_rounded, key: Key('cloud-studio-problem'), color: Colors.amber)),
          _sourceSwitch(),
          IconButton.filledTonal(key: const Key('local-add-folder'), tooltip: 'Add a folder', onPressed: () => _pickLocal(folder: true), icon: const Icon(Icons.create_new_folder_outlined)),
          IconButton(key: const Key('local-add-songs'), tooltip: 'Add songs', onPressed: () => _pickLocal(folder: false), icon: const Icon(Icons.library_add_outlined)),
          ...widget.actions,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_local && _canLocal) return _localBuild();
    if (_loading && _player == null) {
      return _message(Icons.cloud_sync_rounded, 'Loading your Cloud Library…', const [CircularProgressIndicator()]);
    }
    final config = _config;
    if (config == null || !config.canRead) {
      return _message(Icons.cloud_off_rounded, 'To play your songs here, tell this page where your Cloud Library is: the public address of your bucket. It is kept in this browser only.', [
        FilledButton.icon(key: const Key('cloud-studio-setup'), onPressed: _settings, icon: const Icon(Icons.settings_rounded), label: const Text('Set up the Cloud Library')),
      ]);
    }
    final player = _player;
    if (player == null) {
      return _message(Icons.error_outline_rounded, _error ?? 'The Cloud Library could not be read.', [
        FilledButton(key: const Key('cloud-studio-retry'), onPressed: _load, child: const Text('Try again')),
        OutlinedButton(onPressed: _settings, child: const Text('Settings')),
      ]);
    }
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) => StudioShell(
        // A new catalog makes a new screen, so the lists are read again.
        key: ObjectKey(player.catalog),
        session: player,
        brand: 'RemoteTunes Cloud',
        canEditPlaylists: false,
        onEdit: _edit,
        modeSwitch: widget.modeSwitch,
        actions: [
          if (player.problem != null) Tooltip(message: player.problem!, child: const Icon(Icons.warning_amber_rounded, key: Key('cloud-studio-problem'), color: Colors.amber)),
          if (_canLocal) _sourceSwitch(),
          // Only where the browser can pick files from the computer.
          if (ref.watch(cloudSongPickerProvider) != null)
            IconButton.filledTonal(key: const Key('cloud-studio-upload'), tooltip: 'Upload songs', onPressed: _upload, icon: const Icon(Icons.cloud_upload_outlined)),
          IconButton(key: const Key('cloud-studio-refresh'), tooltip: 'Read the library again', icon: const Icon(Icons.refresh_rounded), onPressed: _load),
          ...widget.actions,
          IconButton(key: const Key('cloud-studio-settings'), tooltip: 'Cloud settings', icon: const Icon(Icons.settings_outlined), onPressed: _settings),
        ],
      ),
    );
  }
}
