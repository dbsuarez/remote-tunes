/// Tube-oke (YouTube in the app; the name is a setting): browse YouTube's own site (or search with a key), play in YouTube's own player inside the app's
/// Now Playing, keep lists on this phone, and dim the screen while it plays.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../backup/backup_screen.dart' show writeNewFile;
import '../library/folder_browser.dart';
import '../music/landscape_player.dart' show TiltWatcher;
import '../music/now_playing_view.dart';

import 'youtube_browser.dart';
import 'youtube_lists.dart';
import 'youtube_lists_screen.dart';
import 'youtube_names.dart';
import 'youtube_player.dart';
import 'youtube_search.dart';
import 'youtube_session.dart';
import '../tv/tv_log.dart';
import '../../core/app_orientation.dart';

const _screen = MethodChannel('remotetunes/screen');
const _kKey = ytKeyKey;

/// Whether searching is done on YouTube's site (else with the key).
const _kBrowser = 'rt.youtube.browser';

/// What was on last: a saved list's name, or a link.
const _kLast = 'rt.youtube.last';

class YouTubeScreen extends StatefulWidget {
  const YouTubeScreen({
    super.key,
    this.player,
    this.beforePlaying,
    this.sendToTv,
    this.bundled = bundledYtLists,
    this.client,
    this.saveFile,
    this.openFile,
    this.browser,
    this.name = 'Tube-oke',
    this.startWith,
  });

  /// Plays these videos as it opens (from the karaoke list), instead of what was on last.
  final YtRequest? startWith;

  /// What the screen is called (a setting).
  final String name;

  /// What plays, and the browser (a test passes pretend ones).
  final YtPlayer Function()? player;
  final YtBrowser Function()? browser;

  /// Stops the app's own music, so the two do not play over each other.
  final Future<void> Function()? beforePlaying;

  /// Sends a list to the TV that is linked (false: no TV is linked). Null: this phone cannot (the Controller).
  final Future<bool> Function(String name, List<String> ids)? sendToTv;

  /// The lists this build carries, and what asks YouTube (a test passes its own).
  final Future<String?> Function() bundled;
  final http.Client? client;

  /// How a file of lists is written and chosen (the app's own file browser, unless a test says otherwise).
  final Future<bool> Function(String name, Uint8List bytes)? saveFile;
  final Future<Uint8List?> Function()? openFile;

  @override
  State<YouTubeScreen> createState() => _YouTubeScreenState();
}

class _YouTubeScreenState extends State<YouTubeScreen> with WidgetsBindingObserver {
  final _input = TextEditingController();
  final _keyInput = TextEditingController();
  final _box = GlobalKey();
  late final YtNames _names = YtNames(client: widget.client);
  YtSession? _session;
  YtBrowser? _browser;
  final _heard = <StreamSubscription<Object?>>[];
  YtPage? _page;

  /// The search and the lists are in view (else Now Playing is).
  bool _browsing = true;
  bool _useBrowser = true;
  String _key = '';
  bool _askKey = false;
  bool _playlists = false;

  /// Searches look for karaoke versions.
  bool _karaoke = false;

  /// The list the songs tapped on YouTube's site are put in (null: they play).
  String? _saveTo;
  bool _busy = false;
  bool _dim = false;

  /// The phone is on its side: the video fills the screen.
  bool _full = false;
  late final TiltWatcher _tilt = TiltWatcher(onChange: _tilted);
  String? _problem;
  List<YtResult> _results = const [];
  List<YtList> _lists = const [];
  String? _current;

  /// A playlist being played so that it can be kept as a list once the player has said what is in it.
  ({String name, String id, String before})? _saving;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tell('keepOn', true);
    unawaited(_start());
  }

  /// Opens with what was on last time (the first saved list, the first time).
  Future<void> _start() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    _key = prefs.getString(_kKey) ?? '';
    _useBrowser = prefs.getBool(_kBrowser) ?? true;
    final lists = await loadYtLists(prefs, bundled: widget.bundled);
    if (!mounted) return;
    setState(() => _lists = lists);
    if (_useBrowser) _ensureBrowser();
    if (widget.startWith case final start?) return _play(start);
    final last = prefs.getString(_kLast) ?? lists.firstOrNull?.name;
    if (last == null || _session != null) return;
    final list = lists.where((l) => l.name == last).firstOrNull;
    if (list != null) return _playList(list);
    final link = YtRequest.fromLink(last);
    if (link == null) return;
    _input.text = last;
    await _open(link);
  }

  void _ensureBrowser() {
    if (_browser != null) return;
    final browser = _browser = (widget.browser ?? WebViewYtBrowser.new)();
    _heard
      ..add(browser.opened.listen((id) => unawaited(_tapped(id))))
      ..add(browser.pages.listen((p) {
        if (mounted) setState(() => _page = p);
      }));
  }

  Future<void> _remember(String what) async => (await SharedPreferences.getInstance()).setString(_kLast, what);

  Future<void> _keepLists(List<YtList> lists) async {
    setState(() => _lists = lists);
    await saveYtLists(await SharedPreferences.getInstance(), lists);
  }

  Future<void> _playList(YtList list, {int start = 0}) {
    setState(() => _current = list.name);
    unawaited(_remember(list.name));
    return _play(YtRequest(videos: list.videos.take(200).toList(), start: start));
  }

  /// A video tapped on YouTube's site: it plays, or (saving songs) it goes in the list.
  Future<void> _tapped(String id) {
    final list = _saveTo;
    return list == null ? _playVideo(id) : _addTo(list, id);
  }

  /// Saving songs: those tapped on the site go in a list instead of playing, so many can be picked in a row.
  Future<void> _toggleSaving() async {
    if (_saveTo != null) return setState(() => _saveTo = null);
    final name = await pickYtList(context, _lists);
    if (name == null || !mounted) return;
    setState(() => _saveTo = name);
    _say('Tap the songs you want. They go in "$name".');
  }

  /// A video from the browser.
  Future<void> _playVideo(String id) {
    if (!mounted) return Future.value();
    setState(() => _current = null);
    unawaited(_remember('https://www.youtube.com/watch?v=$id'));
    return _play(YtRequest(videos: [id]));
  }

  /// Plays a link. YouTube's player refuses some playlists, so their videos are handed to it one by one where the app
  /// knows them: read with the key, or from a saved list.
  Future<void> _open(YtRequest link) async {
    final id = link.playlist;
    if (id == null) return _play(link);
    final saved = _lists.where((l) => l.playlist == id).firstOrNull;
    var videos = saved?.videos ?? const <String>[];
    if (_key.isNotEmpty) {
      try {
        final fresh = await YouTubeSearch(_key, client: widget.client).videosOf(id);
        if (fresh.isNotEmpty) {
          videos = fresh;
          if (saved != null) await _keepLists(withYtList(_lists, YtList(name: saved.name, videos: fresh, playlist: id)));
        }
      } on YtProblem catch (e) {
        logProblem('YouTube: reading a playlist', e);
        // The player may still manage by itself, or there is a saved copy.
      }
      if (!mounted) return;
    }
    await _play(videos.isEmpty ? link : YtRequest(videos: videos.take(200).toList()));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tilt.stop();
    if (_full) _upright();
    _tell('dim', false);
    _tell('keepOn', false);
    for (final s in _heard) {
      s.cancel();
    }
    _browser?.dispose();
    _session?.dispose();
    _session?.player.dispose();
    _input.dispose();
    _keyInput.dispose();
    super.dispose();
  }

  void _tell(String what, bool on) => unawaited(_screen.invokeMethod<void>(what, on).catchError((Object _) {}));

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // YouTube's player must be on show: with the screen off or the app left, the video pauses.
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) unawaited(_session?.player.pause());
  }

  Future<void> _play(YtRequest request) async {
    try {
      await widget.beforePlaying?.call();
    } catch (e) {
      logProblem('YouTube: stopping the music', e);
    }
    if (!mounted) return;
    var session = _session;
    if (session == null) {
      final player = widget.player?.call() ?? WebViewYtPlayer();
      session = YtSession(player, names: _names, client: widget.client, onChanged: () {
        if (!mounted) return;
        setState(() {});
        _checkSaving();
      });
    }
    setState(() {
      _session = session;
      _problem = null;
      _browsing = false;
    });
    // Already on its side when the first video starts: full screen at once, not at the next turn.
    if (AppOrientation.followPhone && _phoneSideways == true) _tilted(true);
    await session.load(request);
  }

  Future<void> _go() async {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    FocusScope.of(context).unfocus();
    final link = YtRequest.fromLink(text);
    if (link != null) {
      setState(() => _current = null);
      unawaited(_remember(text));
      return _open(link);
    }
    if (_key.isEmpty) {
      setState(() => _askKey = true);
      return;
    }
    setState(() {
      _busy = true;
      _problem = null;
      _askKey = false;
    });
    try {
      final found = await YouTubeSearch(_key, client: widget.client).find(_karaoke && !text.toLowerCase().contains('karaoke') ? '$text karaoke' : text, playlists: _playlists);
      if (!mounted) return;
      setState(() {
        _results = found;
        if (found.isEmpty) _problem = 'Nothing found.';
      });
    } on YtProblem catch (e) {
      if (mounted) setState(() => _problem = e.message);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _saveKey() async {
    final key = _keyInput.text.trim();
    if (key.isEmpty) return;
    _key = key;
    await (await SharedPreferences.getInstance()).setString(_kKey, key);
    if (!mounted) return;
    setState(() => _askKey = false);
    if (_input.text.trim().isNotEmpty) await _go();
  }

  /// The saved lists, from the player: a tap plays one.
  Future<void> _chooseList() async {
    final chosen = await showModalBottomSheet<Object>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final list in _lists)
              ListTile(
                leading: Icon(list.name == _current ? Icons.equalizer_rounded : Icons.playlist_play_rounded),
                title: Text(list.name),
                subtitle: Text('${list.videos.length} songs'),
                selected: list.name == _current,
                onTap: () => Navigator.of(context).pop(list),
              ),
            ListTile(
              key: const Key('yt-edit-lists'),
              leading: const Icon(Icons.edit_note_rounded),
              title: const Text('Edit my lists…'),
              onTap: () => Navigator.of(context).pop('edit'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (chosen is YtList) await _playList(chosen);
    if (chosen == 'edit') await _manageLists();
  }

  Future<void> _manageLists() => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (ctx) => YtListsScreen(
          lists: _lists,
          names: _names,
          onChanged: (lists) => unawaited(_keepLists(lists)),
          onPlay: (list, start) {
            Navigator.of(ctx).pop();
            unawaited(_playList(list, start: start));
          },
        ),
      ));

  /// Chooses one of the lists and sends it to the TV, which plays it itself.
  Future<void> _playOnTv() async {
    final send = widget.sendToTv;
    if (send == null) return;
    if (_lists.isEmpty) return _say('Make a list first (My lists).');
    final list = await showModalBottomSheet<YtList>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('Play on the TV')),
            for (final l in _lists)
              ListTile(key: Key('yt-tv-${l.name}'), leading: const Icon(Icons.tv_rounded), title: Text(l.name), subtitle: Text('${l.videos.length} songs'), onTap: () => Navigator.pop(ctx, l)),
          ],
        ),
      ),
    );
    if (list == null) return;
    final sent = await send(list.name, list.videos);
    if (mounted) _say(sent ? '"${list.name}" is playing on the TV.' : 'No TV is linked. Menu > Where should the music play? > a TV.');
  }

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  /// Puts a video in one of the owner's lists (asking which).
  Future<void> _addVideo(String id) async {
    if (id.isEmpty) return;
    final name = await pickYtList(context, _lists);
    if (name == null || !mounted) return;
    await _addTo(name, id);
  }

  Future<void> _addTo(String name, String id) async {
    if (!mounted) return;
    final had = _lists.where((l) => l.name == name).firstOrNull?.videos.contains(id) ?? false;
    await _keepLists(withYtVideo(_lists, name, id));
    unawaited(_names.save());
    if (mounted) _say(had ? 'It is in "$name" already.' : 'Added to "$name".');
  }

  /// A playlist or channel from the browser: kept as a list (and played, when asked).
  Future<void> _savePage(YtPage page, {required bool play}) async {
    final id = page.playlistId ?? page.uploadsId;
    if (id == null) return;
    final name = freeYtName(_lists, page.name);
    if (_key.isNotEmpty) {
      try {
        final videos = await YouTubeSearch(_key, client: widget.client).videosOf(id);
        if (!mounted) return;
        if (videos.isEmpty) return _say('There is nothing in it.');
        final list = YtList(name: name, videos: videos, playlist: id);
        await _keepLists(withYtList(_lists, list));
        if (!mounted) return;
        _say('Saved "$name" (${videos.length} songs${videos.length >= 200 ? ', the first 200' : ''}).');
        if (play) await _playList(list);
      } on YtProblem catch (e) {
        if (mounted) _say(e.message);
      }
      return;
    }
    // Without a key the player is asked for it, and the list is kept once it says what is in it.
    _saving = (name: name, id: id, before: _session?.videos.join(',') ?? '');
    _say('Playing it. It is saved as "$name" once its songs are known.');
    await _open(YtRequest(playlist: id));
  }

  void _checkSaving() {
    final saving = _saving;
    final session = _session;
    if (saving == null || session == null) return;
    if (session.problem != null) {
      _saving = null;
      _say("YouTube's player will not open this one. With a key (the key button) the app can read it itself.");
    } else if (session.videos.isNotEmpty && session.videos.join(',') != saving.before) {
      _saving = null;
      final list = YtList(name: saving.name, videos: session.videos.take(200).toList(), playlist: saving.id);
      unawaited(_keepLists(withYtList(_lists, list)).then((_) {
        if (mounted) _say('Saved "${saving.name}" (${list.videos.length} songs).');
      }));
    }
  }

  /// Saves in a folder chosen in the app's own browser (false: given up).
  Future<bool> _save(String name, Uint8List bytes) async {
    final custom = widget.saveFile;
    if (custom != null) return custom(name, bytes);
    final folder = await showFolderBrowser(context, title: 'Save the lists', action: 'Save here', showTypes: const {'json'}, needsAllFiles: true);
    if (folder == null) return false;
    await writeNewFile(folder, name, bytes);
    return true;
  }

  Future<Uint8List?> _choose() async {
    final custom = widget.openFile;
    if (custom != null) return custom();
    final path = await showFileBrowser(context, title: 'Choose a file of lists', extensions: const {'json'}, needsAllFiles: true);
    return path == null ? null : File(path).readAsBytes();
  }

  Future<void> _export() async {
    if (_lists.isEmpty) return _say('There are no saved lists yet.');
    try {
      final saved = await _save(ytListsFileName, exportYtLists(await SharedPreferences.getInstance(), _lists));
      if (saved && mounted) _say('Saved. Send the file to your other phone, then Import lists there.');
    } catch (e) {
      logProblem('YouTube: saving the lists', e);
      if (mounted) _say('The file could not be saved.');
    }
  }

  Future<void> _import() async {
    try {
      final bytes = await _choose();
      if (bytes == null || !mounted) return;
      final result = await importYtLists(await SharedPreferences.getInstance(), _lists, bytes);
      if (!mounted) return;
      if (result == null) return _say('That is not a file of YouTube lists.');
      setState(() => _lists = result.lists);
      _say(result.taken == 1 ? '1 list imported.' : '${result.taken} lists imported.');
    } catch (e) {
      logProblem('YouTube: reading the lists', e);
      if (mounted) _say('The file could not be read.');
    }
  }

  Future<void> _toggleSearch() async {
    final browser = !_useBrowser;
    setState(() {
      _useBrowser = browser;
      _askKey = false;
    });
    await (await SharedPreferences.getInstance()).setBool(_kBrowser, browser);
    if (browser) _ensureBrowser();
  }

  /// A tap on a result plays it and carries on down the list.
  Future<void> _pick(YtResult r) {
    setState(() => _current = null);
    if (r.playlistId != null) {
      unawaited(_remember('https://www.youtube.com/playlist?list=${r.playlistId}'));
      return _open(YtRequest(playlist: r.playlistId));
    }
    final videos = [for (final x in _results) if (x.videoId != null) x.videoId!];
    return _play(YtRequest(videos: videos, start: videos.indexOf(r.videoId!)));
  }

  /// The turn is read from the phone's own sense of it (the app may be kept upright).
  void _tilted(bool sideways) {
    if (!mounted) return;
    if (!sideways) {
      if (_full) _setFull(false);
    } else if (!_full && !_dim && _session != null && (ModalRoute.of(context)?.isCurrent ?? true)) {
      _setFull(true);
    }
  }

  /// A phone on its side (not a tablet, which is sideways by nature) plays the video full screen. When the app turns with
  /// the phone the screen's shape tells it; when it is kept upright, the phone's sensor does.
  bool? _phoneSideways;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!AppOrientation.followPhone) {
      _tilt.start();
      return;
    }
    _tilt.stop();
    final size = MediaQuery.sizeOf(context);
    final sideways = size.width > size.height && size.shortestSide < 600;
    if (sideways == _phoneSideways) return;
    final was = _phoneSideways;
    _phoneSideways = sideways;
    if (was == null && !sideways) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _tilted(sideways));
  }

  void _setFull(bool full) {
    setState(() => _full = full);
    if (!full) return _upright();
    // Turned with the app, it turns back the same way (held sideways it could not be stood up again).
    AppOrientation.hold(this, AppOrientation.followPhone ? AppOrientation.turnable : AppOrientation.sideways);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  void _upright() {
    AppOrientation.release(this);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  void _setDim(bool dim) {
    setState(() => _dim = dim);
    _tell('dim', dim);
    SystemChrome.setEnabledSystemUIMode(dim ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
  }

  /// The back button: a step back in the browser, then to the player, then out.
  Future<void> _back() async {
    if (await (_browser?.back() ?? Future.value(false))) return;
    if (!mounted) return;
    if (_session != null) {
      setState(() => _browsing = false);
    } else {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final video = session == null ? null : KeyedSubtree(key: _box, child: session.player.view);
    if (_full && video != null) {
      // Only the video, with YouTube's own controls. Back (or standing the phone up) returns.
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (_, __) => _setFull(false),
        child: Scaffold(backgroundColor: Colors.black, body: SizedBox.expand(child: video)),
      );
    }
    if (_dim && video != null) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (_, __) => _setDim(false),
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            fit: StackFit.expand,
            children: [
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // As small as YouTube allows its player to be (a small one is usually sent a smaller picture).
                  SizedBox(width: 220, height: 200, child: video),
                  const SizedBox(height: 24),
                  const Text('Locked. Hold anywhere to unlock.', style: TextStyle(color: Colors.white24)),
                ],
              ),
              // Nothing to see: it only keeps a pocket from pressing things.
              GestureDetector(key: const Key('yt-lock'), behavior: HitTestBehavior.opaque, onTap: () {}, onLongPress: () => _setDim(false)),
            ],
          ),
        ),
      );
    }
    final playing = session != null && !_browsing;
    return PopScope(
      // In the browser the back button goes back a page first.
      canPop: playing || !_useBrowser,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_back());
      },
      child: Scaffold(
        appBar: AppBar(
          // Searching, with something playing: the cross closes the search and goes back to what is playing.
          leading: session != null && _browsing
              ? IconButton(
                  key: const Key('yt-close-search'),
                  tooltip: 'Close the search',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => setState(() => _browsing = false),
                )
              : null,
          title: Text(widget.name),
          actions: [
            if (session != null && _browsing)
              TextButton.icon(
                key: const Key('yt-browse'),
                onPressed: () => setState(() => _browsing = false),
                icon: const Icon(Icons.music_video_rounded),
                label: const Text('Now playing'),
              )
            else if (session != null)
              IconButton(
                key: const Key('yt-browse'),
                tooltip: 'Search and lists',
                icon: const Icon(Icons.search_rounded),
                onPressed: () => setState(() => _browsing = true),
              ),
            IconButton(
              tooltip: 'YouTube key',
              icon: const Icon(Icons.key_rounded),
              onPressed: () => setState(() {
                _keyInput.text = _key;
                _askKey = !_askKey;
                if (_askKey) _browsing = true;
              }),
            ),
            PopupMenuButton<String>(
              key: const Key('yt-menu'),
              onSelected: (v) => switch (v) {
                'export' => _export(),
                'import' => _import(),
                'manage' => _manageLists(),
                'tv' => _playOnTv(),
                _ => _toggleSearch(),
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'manage', child: Text('My lists')),
                if (widget.sendToTv != null) const PopupMenuItem(value: 'tv', child: Text('Play a list on the TV')),
                const PopupMenuItem(value: 'export', child: Text('Export lists')),
                const PopupMenuItem(value: 'import', child: Text('Import lists')),
                PopupMenuItem(value: 'search', child: Text(_useBrowser ? 'Search with my key instead' : 'Search on the YouTube site instead')),
              ],
            ),
          ],
        ),
        body: playing ? _player(session, video!) : (_useBrowser ? _browsePage(session, video) : _keySearch(session, video)),
      ),
    );
  }

  /// Now Playing, the app's own, with the video where the cover goes.
  Widget _player(YtSession session, Widget video) => NowPlayingView(
        session: session,
        header: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (_lists.isNotEmpty)
              Flexible(
                child: OutlinedButton.icon(
                  key: const Key('yt-lists'),
                  onPressed: _chooseList,
                  icon: const Icon(Icons.queue_music_rounded),
                  label: Text(_current ?? 'Lists', maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              key: const Key('yt-add'),
              onPressed: session.videoId.isEmpty ? null : () => _addVideo(session.videoId),
              icon: const Icon(Icons.playlist_add_rounded),
              label: const Text('Add'),
            ),
          ],
        ),
        // The app's own player design, with the video where the cover goes (never smaller than YouTube asks).
        picture: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 200),
          child: AspectRatio(aspectRatio: 16 / 9, child: video),
        ),
        onNight: () => _setDim(true),
        extras: session.problem == null || session.videoId.isEmpty
            ? null
            : TextButton(onPressed: () => openInYouTube(session.videoId), child: const Text('Open in YouTube')),
      );

  /// What is playing, small, above the browser or the results (it has to stay on show to play).
  List<Widget> _miniPlayer(YtSession? session, Widget? video) => [
        if (video != null) ...[
          Padding(
            padding: const EdgeInsets.only(top: 8),
            // Never more than a part of the screen, so the list stays in reach when the phone is sideways.
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.4),
              child: AspectRatio(aspectRatio: 16 / 9, child: video),
            ),
          ),
          Row(children: [
            IconButton(tooltip: 'Previous', onPressed: () => session!.previous(), icon: const Icon(Icons.skip_previous_rounded)),
            IconButton(tooltip: 'Next', onPressed: () => session!.next(), icon: const Icon(Icons.skip_next_rounded)),
            Expanded(child: Text(session!.state.title, maxLines: 2, overflow: TextOverflow.ellipsis)),
            IconButton(key: const Key('yt-mini-add'), tooltip: 'Add to a list', onPressed: session.videoId.isEmpty ? null : () => _addVideo(session.videoId), icon: const Icon(Icons.playlist_add_rounded)),
          ]),
        ],
      ];

  Widget _chips({required bool withKinds}) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(children: [
          if (withKinds) ...[
            ChoiceChip(label: const Text('Videos'), selected: !_playlists, onSelected: (_) => setState(() => _playlists = false)),
            const SizedBox(width: 8),
            ChoiceChip(label: const Text('Playlists'), selected: _playlists, onSelected: (_) => setState(() => _playlists = true)),
            const SizedBox(width: 8),
            FilterChip(key: const Key('yt-karaoke'), label: const Text('Karaoke'), selected: _karaoke, onSelected: (v) => setState(() => _karaoke = v)),
          ] else
            FilterChip(
              key: const Key('yt-save-mode'),
              avatar: const Icon(Icons.playlist_add_rounded, size: 18),
              label: Text(_saveTo == null ? 'Save songs' : 'Saving to "$_saveTo"'),
              selected: _saveTo != null,
              showCheckmark: false,
              onSelected: (_) => unawaited(_toggleSaving()),
            ),
          // The saved lists, a tap away.
          for (final list in _lists) ...[
            const SizedBox(width: 8),
            ActionChip(
              avatar: Icon(list.name == _current ? Icons.equalizer_rounded : Icons.playlist_play_rounded, size: 18),
              label: Text(list.name),
              onPressed: () => _playList(list),
            ),
          ],
          const SizedBox(width: 8),
          ActionChip(
            key: const Key('yt-my-lists'),
            avatar: const Icon(Icons.edit_note_rounded, size: 18),
            label: const Text('My lists'),
            onPressed: _manageLists,
          ),
        ]),
      );

  Widget _keyPanel() => !_askKey
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'A free YouTube key lets the app search without the site, and read playlists YouTube\'s player refuses. At console.cloud.google.com: make a project, switch on "YouTube Data API v3", then Credentials > Create credentials > API key.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              Row(children: [
                Expanded(child: TextField(key: const Key('yt-key'), controller: _keyInput, obscureText: true, decoration: const InputDecoration(labelText: 'API key'), onSubmitted: (_) => _saveKey())),
                TextButton(onPressed: _saveKey, child: const Text('Save')),
              ]),
            ],
          ),
        );

  /// YouTube's own site, with the saved lists above it and a bar when the page is a playlist or a channel.
  Widget _browsePage(YtSession? session, Widget? video) {
    final page = _page;
    return Column(
      children: [
        ..._miniPlayer(session, video),
        const SizedBox(height: 4),
        _chips(withKinds: false),
        _keyPanel(),
        if (page != null && page.savable)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
            child: Row(children: [
              Expanded(child: Text(page.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall)),
              TextButton(key: const Key('yt-page-play'), onPressed: () => _open(YtRequest(playlist: page.playlistId ?? page.uploadsId)), child: const Text('Play')),
              FilledButton(key: const Key('yt-page-save'), onPressed: () => _savePage(page, play: false), child: const Text('Save as list')),
            ]),
          ),
        Expanded(child: _browser?.view ?? const SizedBox.shrink()),
      ],
    );
  }

  /// Search with the key: the field, and what was found.
  Widget _keySearch(YtSession? session, Widget? video) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
            child: TextField(
              key: const Key('yt-input'),
              controller: _input,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _go(),
              decoration: InputDecoration(
                hintText: 'Search, or paste a video or playlist link',
                suffixIcon: IconButton(icon: const Icon(Icons.search_rounded), onPressed: _go),
              ),
            ),
          ),
          _chips(withKinds: true),
          _keyPanel(),
          ..._miniPlayer(session, video),
          if (_busy) const LinearProgressIndicator(),
          if (_problem != null) ListTile(leading: const Icon(Icons.info_outline_rounded), title: Text(_problem!)),
          Expanded(
            child: ListView.builder(
              itemCount: _results.length,
              itemBuilder: (context, i) {
                final r = _results[i];
                return ListTile(
                  leading: r.thumbnail == null
                      ? Icon(r.playlistId != null ? Icons.playlist_play_rounded : Icons.play_circle_outline_rounded)
                      : Image.network(r.thumbnail!, width: 72, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.play_circle_outline_rounded)),
                  title: Text(r.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                  subtitle: Text(r.channel, maxLines: 1, overflow: TextOverflow.ellipsis),
                  selected: r.videoId != null && r.videoId == session?.videoId,
                  onTap: () => _pick(r),
                  trailing: r.videoId == null
                      ? null
                      : IconButton(
                          key: Key('yt-result-add-$i'),
                          tooltip: 'Add to a list',
                          icon: const Icon(Icons.playlist_add_rounded),
                          onPressed: () {
                            _names.note(r.videoId!, r.title, r.channel);
                            unawaited(_addVideo(r.videoId!));
                          },
                        ),
                );
              },
            ),
          ),
        ],
      );
}
