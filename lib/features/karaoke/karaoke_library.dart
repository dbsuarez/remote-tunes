/// The karaoke songs: the `.mid` and `.kar` files of a folder the owner chose, with a search, and the choice of sounds.
library;

import '../share/get_nearby_screen.dart' show showGetNearby;
import '../share/share_nearby_screen.dart' show ShareNearbyScreen;
import '../setlists/setlists_screen.dart';
import '../setlists/song_traits.dart' show SongMarks;
import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/keep_alive.dart' as core;
import '../library/folder_browser.dart';
import 'edited_songs.dart';
import 'karaoke_engine.dart';
import 'karaoke_player.dart';
import 'karaoke_names.dart';
import 'karaoke_names_screen.dart';
import 'karaoke_intake.dart';
import 'karaoke_keypad.dart';
import 'karaoke_zip_dialog.dart';
import 'karaoke_shelf.dart';
import 'karaoke_prefs.dart';
import 'direct_connect.dart';
import 'party_settings.dart';
import 'karaoke_playlist_ui.dart';
import 'karaoke_reservations.dart';
import '../library/loudness_meter.dart' show AndroidLoudnessMeter;
import 'party_invite.dart';
import 'party_mp3s.dart' show PartyMp3Play, PartyMp3s, isPartyMp3;
import 'party_rules.dart';
import 'party_server.dart';
import 'party_shared.dart';
import 'party_youtube.dart';
import 'party_songbook.dart';
import 'song_reports.dart';
import '../../core/protocol/library_models.dart' show RemoteLyrics;
import '../tv/tv_log.dart' show TvLog, logProblem;
import 'songbook_sheet.dart';
import 'party_stage.dart';
import '../tv/tv_display_screen.dart';
import '../tv/tv_karaoke_engine.dart';
import '../tv/tv_picker.dart';
import 'karaoke_tags.dart';
import 'karaoke_playlists.dart';
import 'karaoke_playlist_file.dart';
import '../backup/backup_screen.dart' show writeNewFile;
import 'last_queue.dart';
import 'machine_numbers.dart';
import 'party_photos_screen.dart';
import 'song_kinds.dart';
import 'song_pack.dart';
import 'soundfont_store.dart';

/// Where the songs (and the song pack) are looked for when no folder was chosen: beside Downloads, Music and so on.
const defaultKaraokeFolder = '/storage/emulated/0/RemoteTunes/DATA';

const karaokeExtensions = {'mid', 'kar', 'midi'};

bool isKaraokeFile(String path) => karaokeExtensions.contains(p.extension(path).toLowerCase().replaceFirst('.', ''));

/// A file name as a song name: "Air_Supply_-_Here_I_am.mid" becomes "Air Supply - Here I am".
String songNameOf(String path) {
  if (isPackPath(path)) return SongPack.current?.byPath(path)?.label ?? path;
  return _fileSongName(path);
}

/// The line under a song in the lists: its folder, or for a song in the pack its number and artist (so a number can be searched).
String songSubtitleOf(String path) {
  if (isPackPath(path)) {
    final s = SongPack.current?.byPath(path);
    if (s == null) return '';
    final other = MachineNumbers.current?.labelOf(s.number);
    final edited = SongPack.current?.edited.containsKey(s.number) ?? false;
    return '${s.number.toString().padLeft(6, '0')}${s.artist.isEmpty ? '' : ' · ${s.artist}'}${other == null ? '' : ' · $other'}${edited ? ' · Edited' : ''}';
  }
  final own = customNumberOf(path);
  if (own != null) return '${own.toString().padLeft(6, '0')} · My songs';
  return p.basename(p.dirname(path));
}

String _fileSongName(String path) => p.basenameWithoutExtension(path).replaceFirst(RegExp(r'^\d{6} - '), '').replaceAll('_', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

/// Shown while the party is on its way (opened by the Party icon): dark, as the party is, so nothing else flashes first.
class PartyOpeningCover extends StatelessWidget {
  const PartyOpeningCover({super.key});

  @override
  Widget build(BuildContext context) => const ColoredBox(
        key: Key('party-opening'),
        color: Color(0xFF0B0B10),
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(width: 36, height: 36, child: CircularProgressIndicator(color: Color(0xFFFF2D95))),
            SizedBox(height: 16),
            Text('Opening the party…', style: TextStyle(color: Colors.white70, fontSize: 18, decoration: TextDecoration.none, fontWeight: FontWeight.w500)),
          ]),
        ),
      );
}

/// What the party's MP3s need of the music Library: a song's file and words, and the words of a file by its names.
typedef PartyMusic = ({Future<File?> Function(int id) file, Future<RemoteLyrics> Function(int id) words, Future<RemoteLyrics> Function(String title, String artist) find, Future<double?> Function(int id) gain});

class KaraokeLibraryScreen extends ConsumerStatefulWidget {
  const KaraokeLibraryScreen({super.key, this.engine, this.store, this.beforePlaying, this.dataFolder = defaultKaraokeFolder, this.customFolder = myKarMidFolder, this.packsFolder = myPacksFolder, this.startInParty = false, this.alwaysParty = false, this.afterParty, this.startQueue = const [], this.openPath, this.linkedTv, this.librarySongs, this.playMusic, this.partyMusic, this.openVideos, this.loadVideos = tubeokeVideos, this.getNearby});

  /// The TV the music is linked to, to sing on (null: none).
  final TvKaraokeEngine? Function()? linkedTv;

  /// A song another app opened with RemoteTunes (a `.kar` or `.mid` file): it plays as soon as the screen is ready.
  final String? openPath;

  /// Opens the party screen as soon as the songs are found, when the owner's setting says so (the app does; a test does not).
  final bool startInParty;

  /// With [startInParty]: the party opens even when the owner's "Start on Party Mode" is off (the Party icon on the
  /// home screen asks for the party itself).
  final bool alwaysParty;

  /// Called when the party screen opened by [startInParty] is ended (the Party icon closes the app then).
  final VoidCallback? afterParty;

  /// Songs (paths) waiting in the queue when the party opens by itself, e.g. a Karaoke Night setlist (the host starts them).
  final List<String> startQueue;

  /// The two places the songs are read from (a test points them at its own folders).
  final String dataFolder;
  final String customFolder;

  /// The small packs of the owner.
  final String packsFolder;

  /// What plays (the phone's synthesizer; a test passes its own).
  final KaraokeEngine? engine;
  final SoundfontStore? store;

  /// Called when a song is opened: the music player is paused here.
  final Future<void> Function()? beforePlaying;

  /// The music Library's songs, for the MP3 choice of the list (null: not offered), and what plays them there ([start] is
  /// the Library id of the one tapped; the others follow).
  final Future<List<LibrarySong>> Function()? librarySongs;
  final Future<void> Function(List<int> ids, int start)? playMusic;

  /// A Library song's file and words, and the words of an MP3 by its names, for the party's MP3s (null: only the files of
  /// RemoteTunes/MP3s, with the words beside them).
  final PartyMusic? partyMusic;

  /// Opens Tube-oke playing these videos from [start] (null: the videos are not offered).
  final Future<void> Function(BuildContext context, List<String> ids, int start)? openVideos;

  /// Reads the Tube-oke videos (a test gives its own).
  final Future<List<OtherSong>> Function() loadVideos;

  /// Gets songs and extras from a phone nearby or the internet; true when files came (null: the real screen, see get_nearby_screen.dart).
  final Future<bool> Function(BuildContext context)? getNearby;

  @override
  ConsumerState<KaraokeLibraryScreen> createState() => _KaraokeLibraryScreenState();
}

class _KaraokeLibraryScreenState extends ConsumerState<KaraokeLibraryScreen> {
  late final KaraokeEngine _engine = widget.engine ?? MidiProEngine();
  late final SoundfontStore _store = widget.store ?? SoundfontStore();
  final _search = TextEditingController();
  final _playlists = KaraokePlaylists();

  /// The songs reserved on the keypad (kept while this screen is open).
  final _reservations = KaraokeReservations();

  /// The song last opened in the player (kept up to date as songs are changed there): marked in the lists.
  final _playing = ValueNotifier<String?>(null);

  /// 0: the songs; 1: the playlists.
  int _tab = 0;
  String _words = '';
  List<String> _songs = const [];

  /// Which kind of songs the list shows, and the songs that are not karaoke files (by their key, see [OtherSong]).
  SongKind _kind = SongKind.midi;
  List<OtherSong> _videos = const [];
  List<OtherSong> _music = const [];
  Map<String, OtherSong> _others = const {};

  /// Everything in one list by name, made when the songs change (not at each letter typed).
  List<String>? _merged;
  Object? _mergedFor;

  List<String> _listOf(SongKind kind) {
    switch (kind) {
      case SongKind.midi:
        return _songs;
      case SongKind.video:
        return [for (final v in _videos) v.key];
      case SongKind.mp3:
        return [for (final m in _music) m.key];
      case SongKind.all:
        final key = (_songs, _videos, _music);
        if (_mergedFor != key) {
          _mergedFor = key;
          unawaited(_mergeAll(key));
        }
        // (While it is mixed: the karaoke songs.)
        return _merged ?? _songs;
    }
  }

  /// Mixes the All list in pieces (the screen draws between them); kept until the songs change.
  Future<void> _mergeAll(Object key) async {
    final t = Stopwatch()..start();
    final merged = await mergedByNameSoftly(_songs, songNameOf, [..._videos, ..._music]);
    if (!mounted || _mergedFor != key) return;
    _timing('karaoke All list: ${merged.length} mixed in ${t.elapsedMilliseconds} ms');
    setState(() => _merged = merged);
  }

  bool _othersAsked = false;

  /// After the karaoke songs are in (not at the same time: they would slow each other), and only if the setting says so.
  Future<void> _startOthers() async {
    if (_othersAsked) return;
    _othersAsked = true;
    if (!await showOthersInKaraoke() || !mounted) return;
    await _loadOthers();
  }

  /// Reads the Tube-oke videos and the Library's songs (again after Tube-oke was open: its lists may have changed).
  Future<void> _loadOthers({bool music = true}) async {
    List<OtherSong> videos = const [];
    var songs = _music;
    final t = Stopwatch()..start();
    if (widget.openVideos != null) {
      try {
        videos = await widget.loadVideos();
      } catch (e) {
        logProblem('karaoke: reading the Tube-oke videos', e);
      }
    }
    _timing('karaoke videos: ${videos.length} in ${t.elapsedMilliseconds} ms');
    t.reset();
    if (!mounted) return;
    if (music && widget.librarySongs != null && widget.playMusic != null) {
      try {
        songs = librarySongs(await widget.librarySongs!());
      } catch (e) {
        logProblem('karaoke: reading the Library', e);
      }
      _timing('karaoke MP3s: ${songs.length} in ${t.elapsedMilliseconds} ms');
    }
    if (!mounted) return;
    setState(() {
      _videos = videos;
      _music = songs;
      _others = {for (final o in [...videos, ...songs]) o.key: o};
      if ((_kind == SongKind.video && videos.isEmpty) || (_kind == SongKind.mp3 && songs.isEmpty)) _kind = SongKind.all;
    });
  }

  /// A video or a Library song tapped: it plays in Tube-oke or in the music player, with the others of its kind shown after it.
  Future<void> _openOther(OtherSong song, List<String> shown) async {
    final same = [for (final k in shown) if (OtherSong.kindOf(k) == song.kind) k];
    if (song.kind == SongKind.video) {
      final ids = [for (final k in same) OtherSong.videoOf(k)!];
      await widget.openVideos?.call(context, ids, ids.indexOf(OtherSong.videoOf(song.key)!));
      if (mounted) await _loadOthers(music: false);
      return;
    }
    final ids = [for (final k in same) OtherSong.musicOf(k)!];
    try {
      await widget.playMusic?.call(ids, OtherSong.musicOf(song.key)!);
      _tell('Playing "${song.title}" in the music player.');
    } catch (e) {
      _tell('That song could not be played.');
    }
  }
  bool _scanning = true;
  String? _message;

  /// How long opening Karaoke takes, step by step (for Send log, and the phone's own log).
  void _timing(String what) {
    TvLog.instance.add(what);
    debugPrint('RT $what');
  }

  @override
  void initState() {
    super.initState();
    _playlists.load();
    // Read before anything is written: the first change of this run must not wipe what the last one left.
    _kept = LastQueue.read();
    _reservations.addListener(_keepQueue);
    unawaited(_party.shared.load());
    unawaited(_scan());
  }

  @override
  void dispose() {
    _playlists.dispose();
    _reservations.removeListener(_keepQueue);
    _reservations.dispose();
    _party.dispose();
    unawaited(DirectConnect.instance.stop());
    _rules.dispose();
    _playing.dispose();
    _search.dispose();
    unawaited(_engine.release());
    super.dispose();
  }

  /// The song being sung now (while the player is open), for the guests' page.
  String? _singingNow;

  /// The party: guests join from a web page and reserve songs (started from the Invite button).
  late final PartyRules _rules = PartyRules(reservations: _reservations);

  final _youtube = PartyYoutube();

  late final PartyServer _party = PartyServer(
    reservations: _reservations,
    rules: _rules,
    search: _partySearch,
    byNumber: _partySong,
    songbook: PartySongbook(KaraokeShelf.songs),
    allSongs: KaraokeShelf.songs,
    onReport: (by, song, reason) => unawaited(SongReports.instance.add(by: by, number: song.number, title: song.title, artist: song.artist, reason: reason)),
    nowPlaying: () => _singingNow,
    remember: true,
    keepAlive: const core.KeepAlive(),
  )..takeList = _takeList;

  /// A list a guest gave becomes a playlist; its videos, a Tube-oke list of the same name.
  Future<String> _takeList(SharedList list) async {
    if (!_playlists.loaded) await _playlists.load();
    final taken = {for (final l in _playlists.lists) l.name.toLowerCase()};
    var name = list.name;
    for (var n = 2; taken.contains(name.toLowerCase()); n++) {
      name = '${list.name} $n';
    }
    final paths = [for (final s in list.songs) if (s['number'] case final int n) if (_partySong(n)?.path case final path?) path];
    final videos = [for (final s in list.songs) if (s['video'] case final String id) (id: id, title: '${s['title']}', artist: '${s['artist']}')];
    if (paths.isNotEmpty && await _playlists.create(name, paths) == null) return 'There are too many playlists. Take one out first.';
    if (videos.isNotEmpty) await _youtube.addList(name, videos);
    await _party.shared.removeGift(list.id);
    if (paths.isEmpty && videos.isEmpty) return 'None of those songs are here any more.';
    return '"$name" is in your ${paths.isEmpty ? 'Tube-oke lists' : videos.isEmpty ? 'playlists' : 'playlists, and its videos in your Tube-oke lists'}.';
  }

  /// The name a song goes with to another phone.
  SongName _nameForFile(String path) {
    final s = SongPack.current?.byPath(path);
    return s != null ? (title: s.title, artist: s.artist) : (title: songNameOf(path), artist: '');
  }

  void _tell(String text) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text)));

  /// All the playlists in a file, saved in a folder chosen in the app's own browser.
  Future<void> _exportPlaylists() async {
    final lists = _playlists.lists;
    final guests = await _party.saved.all();
    if (!mounted) return;
    if (lists.isEmpty && guests.isEmpty) return _tell('There are no playlists yet.');
    final folder = await showFolderBrowser(context, title: 'Save the playlists', action: 'Save here', showTypes: const {'json'}, needsAllFiles: true);
    if (folder == null || !mounted) return;
    try {
      final file = await writeNewFile(folder, karaokePlaylistsFileName, exportKaraokePlaylists(lists, _nameForFile, guests: guests));
      final also = guests.isEmpty ? '' : ' Guests\' saved songs are in it too (${guests.length == 1 ? '1 list' : '${guests.length} lists'}).';
      _tell('Saved as ${p.basename(file.path)}.$also Send it to your other phone, then Import playlists there.');
    } catch (e) {
      logProblem('karaoke: saving the playlists', e);
      if (mounted) _tell('The file could not be saved.');
    }
  }

  /// The playlists of a file from another phone: each song is looked for here by its name too.
  Future<void> _importPlaylists() async {
    final path = await showFileBrowser(context, title: 'Choose a file of playlists', extensions: const {'json'}, needsAllFiles: true);
    if (path == null || !mounted) return;
    try {
      final bytes = await File(path).readAsBytes();
      final read = readKaraokePlaylists(bytes);
      if (!mounted) return;
      if (read == null) return _tell('That is not a file of karaoke playlists.');
      if (!_playlists.loaded) await _playlists.load();
      final finder = SongFinder(
        pack: SongPack.current,
        files: [for (final s in _songs) if (!isPackPath(s)) s],
        nameOf: _nameForFile,
        exists: (f) => File(f).existsSync(),
      );
      final r = await importKaraokePlaylists(_playlists, read, finder);
      final guests = await _party.saved.addAll(readGuestLists(bytes));
      if (!mounted) return;
      final theirs = guests == 0 ? '' : ' Guests\' saved songs: ${guests == 1 ? '1 list' : '$guests lists'}, given back when they join under the same name.';
      final missing = r.missing == 0 ? '' : ' ${r.missing} song${r.missing == 1 ? ' is' : 's are'} not on this phone.';
      _tell(r.lists == 0 && guests == 0 ? 'Nothing new to import.$missing' : '${r.lists == 1 ? '1 playlist' : '${r.lists} playlists'} imported (${r.songs} songs).$missing$theirs');
    } catch (e) {
      logProblem('karaoke: reading the playlists', e);
      if (mounted) _tell('The file could not be read.');
    }
  }

  // The same look-ups as a TV's own party (see karaoke_shelf.dart).
  PartySong? _partySong(int n) => KaraokeShelf.byNumber(n);

  List<PartySong> _partySearch(String words, int limit) => KaraokeShelf.search(words, limit);

  /// Every song a party can sing, for the host panel (the pack's and the numbered ones of MyKarMid).
  List<PartySong> _partySongs() {
    return KaraokeShelf.songs();
  }

  /// The TV to sing on: the one the music is linked to, or one chosen from the list.
  Future<TvKaraokeEngine?> _connectTv(BuildContext context) async => widget.linkedTv?.call() ?? await connectToTv(context);

  /// The waiting list goes to disk at every change, so it outlives the app being closed in the middle of a party.
  void _keepQueue() {
    // An empty list is only written once this run kept songs: until then the kept queue is the last party's.
    if (_reservations.isEmpty && !_keptSome) return;
    _keptSome = true;
    unawaited(LastQueue.keep(_reservations));
  }

  bool _keptSome = false;
  Future<KeptQueue?> _kept = Future.value();

  /// A queue left from a party that closed by itself: brought back, as the setting says (asked, at once, or not). True when it came
  /// back (it then waits for Start the queue).
  /// [KaraokeLibraryScreen.startQueue] goes in the queue, under the host's name (the songs no longer here are left out).
  Future<bool> _queueGiven(List<String> given) async {
    _kept = Future.value(); // the last party's queue is not offered as well
    await _rules.load();
    final known = _songs.toSet();
    final host = _rules.hostName;
    var added = 0;
    for (final path in given) {
      if (known.contains(path) && _reservations.reserve(path, by: host) > 0) added++;
    }
    if (added > 0) _rules.addSinger(host);
    return added > 0;
  }

  Future<bool> _offerLastQueue() async {
    final kept = await _kept;
    _kept = Future.value(); // asked once a run
    if (kept == null || !mounted) return false;
    await _rules.load();
    if (!mounted) return false;
    // A song must still be in the list (a file of MyKarMid, or a pack song, whose path is no file); a YouTube song plays from its
    // video id alone.
    final known = _songs.toSet();
    bool still(String path) => ytIdOf(path) != null || isPartyMp3(path) || known.contains(path);
    final songs = [for (final e in kept.entries) if (still(e.path) && !_reservations.items.contains(e.path)) e];
    if (songs.isEmpty || _rules.lastQueue == LastQueueMode.never) {
      if (_reservations.isEmpty) await LastQueue.forget();
      return false;
    }
    if (_rules.lastQueue == LastQueueMode.ask) {
      final t = TimeOfDay.fromDateTime(kept.at).format(context);
      final back = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          key: const Key('lq-dialog'),
          title: const Text('Bring back the last queue?'),
          content: Text('${songs.length == 1 ? '1 song was' : '${songs.length} songs were'} waiting when the app closed (last changed at $t).'),
          actions: [
            TextButton(key: const Key('lq-fresh'), onPressed: () => Navigator.pop(ctx, false), child: const Text('START FRESH')),
            FilledButton(key: const Key('lq-back'), onPressed: () => Navigator.pop(ctx, true), child: const Text('BRING BACK')),
          ],
        ),
      );
      if (back != true) {
        if (_reservations.isEmpty) await LastQueue.forget();
        return false;
      }
    }
    return _reservations.putBack(songs) > 0;
  }

  /// The karaoke setlists (Karaoke Night, Warm Up, Slow Songs, Not Sung Yet): Party puts one in this screen's party queue.
  void _setlists() => unawaited(Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (ctx) => SetlistsScreen(
          karaoke: true,
          startParty: (paths) async {
            Navigator.of(ctx).pop();
            await _startParty(given: paths);
          },
        ),
      )));

  /// A party is being opened or is open from here: a second one is not (two parties are two servers, one of them unseen).
  bool _partyOpen = false;

  /// [given]: songs to put in the queue (a setlist), instead of the last party's.
  Future<void> _startParty({bool first = false, List<String>? given}) async {
    if (_partyOpen || PartyStageScreen.showing > 0) return;
    _partyOpen = true;
    try {
      await _openParty(first: first, given: given);
    } finally {
      _partyOpen = false;
    }
  }

  /// The party's MP3s: the files of RemoteTunes/MP3s at once, then the Library's songs as well once they are read.
  void _partyMp3s() {
    var list = PartyMp3s.of();
    final m = widget.partyMusic;
    _party.mp3 = PartyMp3Play(list: () => list, libraryFile: m?.file, libraryWords: m?.words, libraryGain: m?.gain, findWords: m?.find, measure: AndroidLoudnessMeter().measure);
    final library = widget.librarySongs;
    if (m == null || library == null) return;
    unawaited(library().then((songs) => list = PartyMp3s.of(library: songs), onError: (Object e) => logProblem('party mp3s: the Library', e)));
  }

  Future<void> _openParty({bool first = false, List<String>? given}) async {
    await widget.beforePlaying?.call();
    if (!mounted) return;
    _partyMp3s();
    final restored = given != null
        ? await _queueGiven(given)
        : first && widget.startQueue.isNotEmpty
            ? await _queueGiven(widget.startQueue)
            : await _offerLastQueue();
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => PartyStageScreen(
        engine: _engine,
        store: _store,
        reservations: _reservations,
        rules: _rules,
        server: _party,
        port: _rules.port,
        holdQueue: restored,
        songs: _partySongs(),
        onNow: (p) => _singingNow = p,
        youtube: _youtube,
        onSounds: _sounds,
        connectTv: _connectTv,
        linkedTv: widget.linkedTv,
        playlists: _playlists,
        pickFile: (extensions, title) => showFileBrowser(
          context,
          title: title,
          extensions: extensions,
          needsAllFiles: true,
          systemPicker: () async => (await FilePicker.platform.pickFiles(type: FileType.any))?.files.singleOrNull?.path,
        ),
      ),
    ));
    if (first && mounted) {
      if (_covered) setState(() => _covered = false);
      widget.afterParty?.call();
    }
  }

  Future<void> _invite() => showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (_) => PartyInviteSheet(server: _party, port: _rules.port));

  /// The numbered songs of RemoteTunes/MyKarMid by number.
  Map<int, String> _custom = const {};

  /// The right to change files is missing (the songs are sorted and renamed in RemoteTunes/MyKarMid).
  bool _needsAccess = false;

  /// Reads the two places the songs live in, and nowhere else: the song pack in [KaraokeLibraryScreen.dataFolder] and the
  /// owner's own files in [KaraokeLibraryScreen.customFolder] (sorted out first: see [sortMyKarMid]).
  Future<void> _scan() async {
    setState(() {
      _scanning = true;
      _message = null;
    });
    try {
      final t = Stopwatch()..start();
      _needsAccess = !await ref.read(fileAccessProvider).canWriteAll();
      final r = await loadKaraokeShelf(dataFolder: widget.dataFolder, packsFolder: widget.packsFolder, customFolder: widget.customFolder);
      _timing('karaoke songs: ${r.paths.length} in ${t.elapsedMilliseconds} ms');
      _custom = r.custom;
      _songs = r.paths;
      _message = r.problem ?? (r.paths.isEmpty ? null : (r.notes.isEmpty ? null : r.notes.join(' ')));
      if (r.paths.isEmpty && r.problem == null && _needsAccess) _message = 'Allow "All files access" so RemoteTunes can read RemoteTunes/DATA, MyPacks and MyKarMid.';
    } catch (_) {
      _message = 'The songs could not be read.';
    }
    if (mounted) setState(() => _scanning = false);
    if (mounted) unawaited(_startOthers());
    // A file opened from another app plays at once (not the party screen).
    final opened = widget.openPath;
    if (mounted && opened != null && !_openedFile) {
      _openedFile = true;
      _openedParty = true;
      unawaited(_open(opened));
      return;
    }
    if (mounted && widget.startInParty && !_openedParty) {
      _openedParty = true;
      if (_songs.isNotEmpty && (widget.alwaysParty || await startInPartyMode()) && mounted) {
        unawaited(_startParty(first: true));
        return;
      }
    }
    // No party after all (no songs): the list shows, with what it has to say.
    if (mounted && _covered) setState(() => _covered = false);
  }

  /// The party screen was opened by itself once; ending the session leaves the list of songs.
  bool _openedParty = false;

  /// [KaraokeLibraryScreen.alwaysParty]: the list of songs stays covered until the party shows (or cannot: no songs).
  bool _covered = true;
  bool get _cover => widget.alwaysParty && _covered;
  bool _openedFile = false;

  /// The song a number on the keypad stands for: the pack's numbers, and the numbers given in MyKarMid.
  KeypadSong? _byNumber(int typed) {
    final n = ourNumberFor(typed, machine: _rules.machineNumbers);
    final s = SongPack.current?.byNumber(n);
    if (s != null) return KeypadSong(s.path, s.title, s.artist);
    final own = _custom[n];
    return own == null ? null : KeypadSong(own, songNameOf(own));
  }

  /// Plays [path]; with a [queue] (a playlist) the songs after it follow, one by one.
  Future<void> _open(String path, {List<String> queue = const []}) async {
    await widget.beforePlaying?.call();
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => KaraokePlayerScreen(
        path: path,
        engine: _engine,
        store: _store,
        connectTv: _connectTv,
        songs: _songs,
        queue: queue,
        reservations: _reservations,
        onSong: (p) {
          _playing.value = p;
          _singingNow = p;
        },
        pickFile: (extensions, title) => showFileBrowser(
          context,
          title: title,
          extensions: extensions,
          needsAllFiles: true,
          systemPicker: () async => (await FilePicker.platform.pickFiles(type: FileType.any))?.files.singleOrNull?.path,
        ),
      ),
    ));
    _singingNow = null;
  }

  /// Adds the songs, videos and sounds of a zip that someone gave.
  /// Songs and extras from a phone nearby or the internet; what came is read at once.
  Future<void> _getNearby() async {
    final came = await (widget.getNearby ?? (context) => showGetNearby(context))(context);
    if (came && mounted) await _scan();
  }

  void _share() => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ShareNearbyScreen(name: _rules.partyName.isEmpty ? null : _rules.partyName)));

  Future<void> _addFiles() async {
    final path = await showFileBrowser(context, title: 'Choose a karaoke zip', extensions: const {'zip'}, needsAllFiles: true);
    if (path == null || !mounted) return;
    if (await showKaraokeZipDialog(context, path) && mounted) await _scan();
  }

  Future<void> _sounds() async {
    final current = await _store.choice();
    final have = <SoundfontKind>{for (final f in downloadableFonts) if (await _store.hasFont(f)) f.kind};
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _SoundsSheet(store: _store, current: current, have: have, engine: _engine),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final words = _words.trim().toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final all = _listOf(_kind);
    final shown = words.isEmpty
        ? all
        : <String>[
            for (final s in all)
              if (words.every((_others[s]?.search ?? '${songNameOf(s)} ${songSubtitleOf(s)}'.toLowerCase()).contains)) s,
          ];
    if (_cover) return const PartyOpeningCover();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Karaoke'),
        // Everything that is not the songs lives in one menu.
        actions: [
          ValueListenableBuilder<int>(
            valueListenable: _party.guestCount,
            builder: (_, n, child) => Badge(label: Text('$n'), isLabelVisible: n > 0, offset: const Offset(-4, 4), child: child),
            child: PopupMenuButton<String>(
              key: const Key('karaoke-menu'),
              tooltip: 'More',
              onSelected: (v) {
                switch (v) {
                  case 'party':
                    _startParty();
                  case 'invite':
                    _invite();
                  case 'setlists':
                    _setlists();
                  case 'tv':
                    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const TvDisplayScreen(name: 'RemoteTunes (this phone)')));
                  case 'sounds':
                    _sounds();
                  case 'book':
                    showSongbookDialog(context, songs: KaraokeShelf.songs(), partyName: _rules.partyName, machineFirst: _rules.machineNumbers);
                  case 'files':
                    _addFiles();
                  case 'share':
                    _share();
                  case 'get':
                    _getNearby();
                  case 'rescan':
                    _scan();
                  case 'names':
                    _tidyNames();
                  case 'photos':
                    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PartyPhotosScreen()));
                  case 'settings':
                    // The song names may show otherwise now (with capitals or not): the list is drawn again.
                    showPartySettings(context, _rules, onSounds: _sounds).then((_) {
                      if (mounted) setState(() {});
                    });
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(key: const Key('karaoke-party'), value: 'party', enabled: _songs.isNotEmpty, child: const _MenuRow(Icons.celebration_rounded, 'Party mode')),
                const PopupMenuItem(key: Key('karaoke-setlists'), value: 'setlists', child: _MenuRow(Icons.auto_awesome_rounded, 'Setlists')),
                PopupMenuItem(key: const Key('karaoke-invite'), value: 'invite', child: _MenuRow(Icons.qr_code_2_rounded, _party.guestCount.value > 0 ? 'Invite guests (${_party.guestCount.value} joined)' : 'Invite guests')),
                const PopupMenuItem(key: Key('karaoke-tv-screen'), value: 'tv', child: _MenuRow(Icons.tv_rounded, 'Use this device as a TV screen')),
                const PopupMenuItem(key: Key('karaoke-sounds'), value: 'sounds', child: _MenuRow(Icons.piano_rounded, 'Sounds')),
                const PopupMenuItem(key: Key('karaoke-photos'), value: 'photos', child: _MenuRow(Icons.photo_library_rounded, 'Party photos')),
                PopupMenuItem(key: const Key('karaoke-book'), value: 'book', enabled: _songs.isNotEmpty, child: const _MenuRow(Icons.menu_book_rounded, 'Make a songbook (PDF)')),
                PopupMenuItem(key: const Key('karaoke-files'), value: 'files', enabled: !_scanning, child: const _MenuRow(Icons.folder_zip_rounded, 'Add karaoke files')),
                const PopupMenuItem(key: Key('karaoke-share'), value: 'share', child: _MenuRow(Icons.qr_code_2_rounded, 'Share songs and extras')),
                PopupMenuItem(key: const Key('karaoke-get'), value: 'get', enabled: !_scanning, child: const _MenuRow(Icons.download_rounded, 'Get songs and extras')),
                PopupMenuItem(key: const Key('karaoke-rescan'), value: 'rescan', enabled: !_scanning, child: const _MenuRow(Icons.refresh_rounded, 'Look for songs again')),
                PopupMenuItem(key: const Key('karaoke-names'), value: 'names', enabled: !_scanning, child: const _MenuRow(Icons.auto_fix_high_rounded, 'Tidy song names')),
                const PopupMenuDivider(),
                const PopupMenuItem(key: Key('karaoke-settings'), value: 'settings', child: _MenuRow(Icons.settings_rounded, 'Settings')),
              ],
            ),
          ),
        ],
      ),
      body: _songs.isEmpty
          ? Center(
              child: _scanning
                  ? const CircularProgressIndicator()
                  : SingleChildScrollView(
                      // (Sideways, a phone's height is less than the buttons need.)
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.mic_external_on_rounded, size: 56),
                          const SizedBox(height: 12),
                          const Text(
                              'No songs yet. Get them from a phone nearby or from the link you were sent, or add a karaoke zip.\n\n(Or put the song pack, songs.rtidx and songs.rtpack, in RemoteTunes/DATA, and your own .kar and .mid files in RemoteTunes/MyKarMid, at the root of the phone. They are found by themselves.)',
                              textAlign: TextAlign.center),
                          const SizedBox(height: 16),
                          FilledButton.icon(key: const Key('karaoke-get-nearby'), onPressed: _getNearby, icon: const Icon(Icons.download_rounded), label: const Text('Get songs and extras')),
                          const SizedBox(height: 8),
                          OutlinedButton.icon(key: const Key('karaoke-add-files'), onPressed: _addFiles, icon: const Icon(Icons.folder_zip_rounded), label: const Text('Add karaoke files')),
                          if (_needsAccess) ...[
                            const SizedBox(height: 16),
                            FilledButton(key: const Key('karaoke-allow'), onPressed: () => ref.read(fileAccessProvider).openSettings(), child: const Text('Allow access to files')),
                          ],
                          if (_message != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_message!, textAlign: TextAlign.center)),
                        ],
                      ),
                    ),
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: SegmentedButton<int>(
                    key: const Key('karaoke-tabs'),
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 0, icon: Icon(Icons.music_note_rounded), label: Text('Songs')),
                      ButtonSegment(value: 1, icon: Icon(Icons.queue_music_rounded), label: Text('Playlists')),
                      ButtonSegment(value: 2, icon: Icon(Icons.dialpad_rounded), label: Text('Keypad')),
                    ],
                    selected: {_tab},
                    onSelectionChanged: (v) => setState(() => _tab = v.first),
                  ),
                ),
                if (_tab == 2)
                  Expanded(child: SongKeypad(reservations: _reservations, onPlay: (path) => _open(path), lookup: _byNumber, numbersName: _rules.machineNumbers ? MachineNumbers.current?.name : null))
                else if (_tab == 1)
                  Expanded(child: _playlistsTab(theme))
                else ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                    child: TextField(
                      key: const Key('karaoke-search'),
                      controller: _search,
                      decoration: InputDecoration(
                        hintText: 'Search ${all.length} ${switch (_kind) { SongKind.video => 'videos', SongKind.mp3 => 'Library songs', _ => 'songs' }}',
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: _words.isEmpty
                            ? null
                            : IconButton(
                                key: const Key('karaoke-search-clear'),
                                tooltip: 'Clear',
                                icon: const Icon(Icons.close_rounded),
                                onPressed: () {
                                  _search.clear();
                                  setState(() => _words = '');
                                },
                              ),
                        isDense: true,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(28)),
                      ),
                      onChanged: (v) => setState(() => _words = v),
                    ),
                  ),
                  if (_videos.isNotEmpty || _music.isNotEmpty)
                    // Which kind of songs: the karaoke files, the Tube-oke videos, the Library's songs, or all of them.
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                      child: Row(children: [
                        for (final k in SongKind.values)
                          if ((k != SongKind.video || _videos.isNotEmpty) && (k != SongKind.mp3 || _music.isNotEmpty))
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                key: Key('karaoke-kind-${k.name}'),
                                label: Text(k.label),
                                selected: _kind == k,
                                showCheckmark: false,
                                visualDensity: VisualDensity.compact,
                                onSelected: (_) => setState(() => _kind = k),
                              ),
                            ),
                      ]),
                    ),
                  if (_scanning) const LinearProgressIndicator(),
                  if (_message != null) Padding(padding: const EdgeInsets.all(16), child: Text(_message!)),
                  Expanded(
                    child: ValueListenableBuilder<String?>(
                      valueListenable: _playing,
                      builder: (context, playing, _) => ListView.builder(
                      key: const Key('karaoke-list'),
                      itemCount: shown.length,
                      itemBuilder: (context, i) {
                        final path = shown[i];
                        if (_others[path] case final other?) {
                          return ListTile(
                            key: ValueKey('karaoke-song-$path'),
                            leading: Icon(other.kind == SongKind.video ? Icons.smart_display_rounded : Icons.headphones_rounded),
                            title: Text(other.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text(other.kind == SongKind.video ? 'Tube-oke · ${other.artist}' : 'Library${other.artist.isEmpty ? '' : ' · ${other.artist}'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
                            onTap: () => unawaited(_openOther(other, shown)),
                          );
                        }
                        return ListTile(
                          key: ValueKey('karaoke-song-$path'),
                          selected: path == playing,
                          leading: Icon(path == playing ? Icons.graphic_eq_rounded : Icons.music_note_rounded),
                          title: Text(songNameOf(path), maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text(songSubtitleOf(path), maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
                          onTap: () => _open(path),
                          trailing: PopupMenuButton<String>(
                            key: ValueKey('karaoke-menu-$path'),
                            tooltip: 'More',
                            onSelected: (v) {
                              if (v == 'play') {
                                _open(path);
                              } else if (v == 'playlist') {
                                addSongsToKaraokePlaylist(context, _playlists, [path]);
                              } else if (v == 'reserve') {
                                final place = _reservations.reserve(path);
                                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(place == 0 ? 'Reserved already.' : 'Reserved (${place == 1 ? 'next' : 'number $place'}).')));
                              } else if (v == 'first') {
                                _reservations.reserveFirst(path);
                              } else if (v == 'tags') {
                                unawaited(_editTags(path));
                              } else if (v == 'editout') {
                                unawaited(_copyOut(path));
                              } else if (v == 'original') {
                                unawaited(_packsVersion(path));
                              } else if (v == 'all') {
                                // Everything shown now, from this song on, one after the other.
                                _open(path, queue: shown);
                              } else if (v == 'duet' || v == 'birit') {
                                unawaited(_putIn(path, birit: v == 'birit'));
                              }
                            },
                            itemBuilder: (_) => [
                              const PopupMenuItem(value: 'play', child: Text('Play')),
                              const PopupMenuItem(value: 'reserve', child: Text('Reserve (play after the others)')),
                              const PopupMenuItem(value: 'first', child: Text('Play next')),
                              const PopupMenuItem(value: 'playlist', child: Text('Add to a playlist')),
                              const PopupMenuItem(value: 'tags', child: Text('Edit title and artist')),
                              const PopupMenuItem(value: 'all', child: Text('Play this list from here')),
                              if (isPackPath(path)) const PopupMenuItem(value: 'editout', child: Text('Copy out to edit')),
                              if (_editedPath(path) != null) const PopupMenuItem(value: 'original', child: Text("Use the pack's version")),
                              const PopupMenuItem(value: 'duet', child: Text('Put in Duets')),
                              const PopupMenuItem(value: 'birit', child: Text('Put in Birit')),
                            ],
                          ),
                        );
                      },
                    ),
                    ),
                  ),
                ],
              ],
            ),
    );
  }

  /// The owner says this song is a duet (or birit): it is in that setlist from now on (the app found it or not).
  Future<void> _putIn(String path, {required bool birit}) async {
    final messenger = ScaffoldMessenger.of(context);
    await (await SongMarks.load()).mark(path, birit: birit, yes: true);
    messenger.showSnackBar(SnackBar(content: Text('"${songNameOf(path)}" is in ${birit ? 'Birit' : 'Duets'} (Setlists).')));
  }

  /// The owner's changed copy of a song of the pack (null: none, or not a pack song).
  String? _editedPath(String path) {
    final n = packNumberOf(path);
    return n == null ? null : SongPack.current?.edited[n];
  }

  /// A song of the pack copied out to RemoteTunes/MyKarMid/Edited, to be changed with any editor; it plays instead of the pack's.
  Future<String?> _copyOut(String path, {bool tell = true}) async {
    final pack = SongPack.current;
    final n = packNumberOf(path);
    if (pack == null || n == null) return null;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final had = _editedPath(path) != null;
      final file = await copyOutToEdit(pack, n, editedDir(widget.customFolder));
      if (mounted) setState(() {});
      if (tell) {
        messenger.showSnackBar(SnackBar(
          duration: const Duration(seconds: 8),
          content: Text('${had ? 'Already copied out' : 'Copied out'}: MyKarMid/$editedFolder/${p.basename(file)}. Change it there with any editor; it plays instead of the pack\'s song.'),
        ));
      }
      return file;
    } catch (e) {
      logProblem('karaoke: copying a song out of the pack', e);
      messenger.showSnackBar(const SnackBar(content: Text('The song could not be copied out of the pack.')));
      return null;
    }
  }

  /// Title and artist: a song of the pack is copied out first (the pack itself cannot be changed).
  Future<void> _editTags(String path) async {
    if (!isPackPath(path)) {
      // A song of MyKarMid is shown by its file name: the name follows.
      if (await editKaraokeTags(context, path) && customNumberOf(path) != null) {
        if (await nameFileAfterTags(path) != path) await _afterRenames();
      }
      return;
    }
    final file = await _copyOut(path, tell: false);
    if (file == null || !mounted) return;
    if (await editKaraokeTags(context, file)) {
      final pack = SongPack.current;
      if (pack != null) await useEditedFile(pack, packNumberOf(path)!, file);
      if (mounted) setState(() {});
    }
  }

  /// The names of the owner's own songs, tidied (see [proposeNameFixes]).
  Future<void> _tidyNames() async {
    final pack = SongPack.current;
    final known = KnownSongs([if (pack != null) for (final s in pack.songs) (title: s.title, artist: s.artist)]);
    final undo = await nameUndoDir();
    if (!mounted) return;
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => KaraokeNamesScreen(paths: [for (final e in (_custom.entries.toList()..sort((a, b) => a.key.compareTo(b.key)))) e.value], known: known, undoDir: undo),
    ));
    if (changed == true && mounted) await _afterRenames();
  }

  /// Songs were renamed: the playlists (they follow the new names) and the songs are read again.
  Future<void> _afterRenames() async {
    await _playlists.load();
    if (mounted) await _scan();
  }

  /// The changed copy is deleted: the pack's song plays again.
  Future<void> _packsVersion(String path) async {
    final pack = SongPack.current;
    final n = packNumberOf(path);
    if (pack == null || n == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Use the pack's version?"),
        content: Text('Your changed copy (MyKarMid/$editedFolder/${p.basename(_editedPath(path) ?? '')}) is deleted.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(key: const Key('karaoke-use-pack'), onPressed: () => Navigator.pop(context, true), child: const Text('Delete my copy')),
        ],
      ),
    );
    if (ok != true) return;
    await useThePacksVersion(pack, n);
    if (mounted) setState(() {});
  }

  /// The playlists: each opens its page; a button makes a new one.
  Widget _playlistsTab(ThemeData theme) => ListenableBuilder(
        listenable: _playlists,
        builder: (context, _) {
          final lists = _playlists.lists;
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Row(
                  children: [
                    FilledButton.icon(
                      key: const Key('karaoke-new-playlist'),
                      onPressed: () async {
                        final name = await askPlaylistName(context);
                        if (name != null) await _playlists.create(name);
                      },
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('New playlist'),
                    ),
                    const Spacer(),
                    PopupMenuButton<String>(
                      key: const Key('karaoke-playlists-menu'),
                      tooltip: 'Export or import',
                      onSelected: (v) => v == 'export' ? _exportPlaylists() : _importPlaylists(),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'export', child: Text('Export playlists')),
                        PopupMenuItem(value: 'import', child: Text('Import playlists')),
                      ],
                    ),
                  ],
                ),
              ),
              ConstrainedBox(constraints: const BoxConstraints(maxHeight: 220), child: SingleChildScrollView(child: GuestGifts(shared: _party.shared, onTake: _takeList))),
              Expanded(
                child: lists.isEmpty
                    ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('No playlists yet. Make one here, or use the ⋮ button of a song: Add to a playlist.', key: const Key('karaoke-no-playlists'), textAlign: TextAlign.center, style: theme.textTheme.bodyMedium)))
                    : ListView.builder(
                        key: const Key('karaoke-playlists'),
                        itemCount: lists.length,
                        itemBuilder: (context, i) {
                          final l = lists[i];
                          return ListTile(
                            key: ValueKey('karaoke-playlist-${l.id}'),
                            leading: const Icon(Icons.queue_music_rounded),
                            title: Text(l.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text('${l.songs.length} song${l.songs.length == 1 ? '' : 's'}'),
                            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                              builder: (_) => KaraokePlaylistScreen(
                                lists: _playlists,
                                id: l.id,
                                nameOf: songNameOf,
                                playing: _playing,
                                onPlay: (queue, start) => _open(queue[start], queue: queue),
                              ),
                            )),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      );
}

/// An icon and its words, in a menu.
class _MenuRow extends StatelessWidget {
  const _MenuRow(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(children: [Icon(icon, size: 22), const SizedBox(width: 14), Flexible(child: Text(text))]);
}

/// The choice of sounds: the one that comes with the app, the larger one to download, or a file of the owner's.
class _SoundsSheet extends StatefulWidget {
  const _SoundsSheet({required this.store, required this.current, required this.have, required this.engine});

  final SoundfontStore store;
  final SoundfontChoice current;
  final Set<SoundfontKind> have;
  final KaraokeEngine engine;

  @override
  State<_SoundsSheet> createState() => _SoundsSheetState();
}

class _SoundsSheetState extends State<_SoundsSheet> {
  late SoundfontChoice _choice = widget.current;
  late final Set<SoundfontKind> _have = {...widget.have};
  double? _done;
  bool _busy = false;
  String? _error;

  Future<void> _pick(SoundfontChoice c) async {
    await widget.store.choose(c);
    if (mounted) setState(() => _choice = c);
  }

  Future<void> _download(DownloadableFont font) async {
    setState(() {
      _busy = true;
      _error = null;
      _done = 0;
    });
    try {
      final c = await widget.store.downloadFont(font, (d) {
        if (mounted) setState(() => _done = d);
      });
      _have.add(font.kind);
      _choice = c;
    } on SoundfontException catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _own() async {
    final path = await showFileBrowser(
      context,
      title: 'Choose a soundfont',
      extensions: const {'sf2', 'sf3'},
      needsAllFiles: true,
      systemPicker: () async => (await FilePicker.platform.pickFiles(type: FileType.any))?.files.singleOrNull?.path,
    );
    if (path == null) return;
    await _pick(SoundfontChoice(SoundfontKind.own, path));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget radio(SoundfontKind kind, String title, String subtitle, {Widget? trailing, VoidCallback? onTap}) => ListTile(
          key: Key('karaoke-sf-${kind.name}'),
          leading: Icon(_choice.kind == kind ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded),
          title: Text(title),
          subtitle: Text(subtitle),
          trailing: trailing,
          onTap: onTap,
        );
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 4), child: Text('Sounds for the songs', style: theme.textTheme.titleMedium)),
            radio(SoundfontKind.bundled, 'GeneralUser GS', 'Comes with the app, 32 MB.', onTap: () => _pick(SoundfontChoice.bundled)),
            for (final font in downloadableFonts)
              radio(
                font.kind,
                font.name,
                _have.contains(font.kind) ? 'Downloaded. ${font.blurb.split('. ').first}.' : font.blurb,
                trailing: _have.contains(font.kind)
                    ? IconButton(
                        key: Key('karaoke-sf-delete-${font.kind.name}'),
                        tooltip: 'Delete the download',
                        icon: const Icon(Icons.delete_outline_rounded),
                        onPressed: _busy
                            ? null
                            : () async {
                                await widget.store.deleteFont(font);
                                _have.remove(font.kind);
                                _choice = await widget.store.choice();
                                if (mounted) setState(() {});
                              },
                      )
                    : FilledButton(key: Key('karaoke-sf-download-${font.kind.name}'), onPressed: _busy ? null : () => _download(font), child: const Text('Download')),
                onTap: _have.contains(font.kind) ? () async => _pick(SoundfontChoice(font.kind, (await widget.store.fontFile(font)).path)) : null,
              ),
            if (_busy) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: LinearProgressIndicator(key: const Key('karaoke-sf-progress'), value: _done)),
            if (_error != null) Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 0), child: Text(_error!, style: TextStyle(color: theme.colorScheme.error))),
            // The soundfonts put in RemoteTunes/SF on the phone: listed by themselves.
            for (final (i, path) in soundfontsIn().indexed)
              ListTile(
                key: Key('karaoke-sf-file-$i'),
                leading: Icon(_choice.kind == SoundfontKind.own && _choice.path == path ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded),
                title: Text(path.split(RegExp(r'[\\/]')).last, maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: const Text('From the RemoteTunes/SF folder.'),
                onTap: () => _pick(SoundfontChoice(SoundfontKind.own, path)),
              ),
            radio(
              SoundfontKind.own,
              'Another file',
              _choice.kind == SoundfontKind.own && !soundfontsIn().contains(_choice.path) ? _choice.label : 'Choose an .sf2 or .sf3 file from anywhere.',
              onTap: _own,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Text('The new sounds are used the next time a song is opened.', style: theme.textTheme.bodySmall),
            ),
          ],
        ),
      ),
    );
  }
}
