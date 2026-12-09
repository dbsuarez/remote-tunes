/// YouTube (a test): paste a link or search, play in YouTube's own player, and dim the screen while it plays.
library;

import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../music/landscape_player.dart' show TiltWatcher;
import '../music/now_playing_view.dart';

import 'youtube_lists.dart';
import 'youtube_player.dart';
import 'youtube_search.dart';
import 'youtube_session.dart';

/// Saves with Android's own screen (false: given up).
Future<bool> _saveWithAndroid(String name, Uint8List bytes) async =>
    await FilePicker.platform.saveFile(dialogTitle: 'Save the lists', fileName: name, bytes: bytes) != null;

Future<Uint8List?> _openWithAndroid() async =>
    (await FilePicker.platform.pickFiles(type: FileType.any, withData: true))?.files.singleOrNull?.bytes;

const _screen = MethodChannel('remotetunes/screen');
const _kKey = 'rt.youtube.key';

/// What was on last: a saved list's name, or a link.
const _kLast = 'rt.youtube.last';

class YouTubeScreen extends StatefulWidget {
  const YouTubeScreen({super.key, this.player, this.beforePlaying, this.bundled = bundledYtLists, this.client, this.saveFile = _saveWithAndroid, this.openFile = _openWithAndroid});

  /// What plays (a test passes a pretend one).
  final YtPlayer Function()? player;

  /// Stops the app's own music, so the two do not play over each other.
  final Future<void> Function()? beforePlaying;

  /// The lists this build carries, and what asks YouTube (a test passes its own).
  final Future<String?> Function() bundled;
  final http.Client? client;

  /// How a file of lists is written and chosen.
  final Future<bool> Function(String name, Uint8List bytes) saveFile;
  final Future<Uint8List?> Function() openFile;

  @override
  State<YouTubeScreen> createState() => _YouTubeScreenState();
}

class _YouTubeScreenState extends State<YouTubeScreen> with WidgetsBindingObserver {
  final _input = TextEditingController();
  final _keyInput = TextEditingController();
  final _box = GlobalKey();
  YtSession? _session;

  /// The search and the lists are in view (else Now Playing is).
  bool _browsing = true;
  String _key = '';
  bool _askKey = false;
  bool _playlists = false;
  bool _busy = false;
  bool _dim = false;

  /// The phone is on its side: the video fills the screen.
  bool _full = false;
  late final TiltWatcher _tilt = TiltWatcher(onChange: _tilted);
  String? _problem;
  List<YtResult> _results = const [];
  List<YtList> _lists = const [];
  String? _current;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tell('keepOn', true);
    _tilt.start();
    unawaited(_start());
  }

  /// Opens with what was on last time (the first saved list, the first time).
  Future<void> _start() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    _key = prefs.getString(_kKey) ?? '';
    final lists = await loadYtLists(prefs, bundled: widget.bundled);
    if (!mounted) return;
    setState(() => _lists = lists);
    final last = prefs.getString(_kLast) ?? lists.firstOrNull?.name;
    if (last == null || _session != null) return;
    final list = lists.where((l) => l.name == last).firstOrNull;
    if (list != null) return _playList(list);
    final link = YtRequest.fromLink(last);
    if (link == null) return;
    _input.text = last;
    await _open(link);
  }

  Future<void> _remember(String what) async => (await SharedPreferences.getInstance()).setString(_kLast, what);

  Future<void> _playList(YtList list) {
    setState(() => _current = list.name);
    unawaited(_remember(list.name));
    return _play(YtRequest(videos: list.videos.take(200).toList()));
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
          if (saved != null) {
            _lists = [for (final l in _lists) l == saved ? YtList(name: l.name, videos: fresh, playlist: id) : l];
            await saveYtLists(await SharedPreferences.getInstance(), _lists);
          }
        }
      } on YtProblem catch (_) {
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
    } catch (_) {}
    if (!mounted) return;
    var session = _session;
    if (session == null) {
      final player = widget.player?.call() ?? WebViewYtPlayer();
      session = YtSession(player, client: widget.client, onChanged: () {
        if (mounted) setState(() {});
      });
    }
    setState(() {
      _session = session;
      _problem = null;
      _browsing = false;
    });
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
      final found = await YouTubeSearch(_key, client: widget.client).find(text, playlists: _playlists);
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
    await _go();
  }

  /// The saved lists, from the player: a tap plays one.
  Future<void> _chooseList() async {
    final chosen = await showModalBottomSheet<YtList>(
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
          ],
        ),
      ),
    );
    if (chosen != null && mounted) await _playList(chosen);
  }

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _export() async {
    if (_lists.isEmpty) return _say('There are no saved lists yet.');
    try {
      final saved = await widget.saveFile(ytListsFileName, exportYtLists(await SharedPreferences.getInstance(), _lists));
      if (saved && mounted) _say('Saved. Send the file to your other phone, then Import lists there.');
    } catch (_) {
      if (mounted) _say('The file could not be saved.');
    }
  }

  Future<void> _import() async {
    try {
      final bytes = await widget.openFile();
      if (bytes == null || !mounted) return;
      final result = await importYtLists(await SharedPreferences.getInstance(), _lists, bytes);
      if (!mounted) return;
      if (result == null) return _say('That is not a file of YouTube lists.');
      setState(() => _lists = result.lists);
      _say(result.taken == 1 ? '1 list imported.' : '${result.taken} lists imported.');
    } catch (_) {
      if (mounted) _say('The file could not be read.');
    }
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

  /// The app is held upright elsewhere, so the turn is read from the phone's own sense of it.
  void _tilted(bool sideways) {
    if (!mounted) return;
    if (!sideways) {
      if (_full) _setFull(false);
    } else if (!_full && !_dim && _session != null && (ModalRoute.of(context)?.isCurrent ?? true)) {
      _setFull(true);
    }
  }

  void _setFull(bool full) {
    setState(() => _full = full);
    if (!full) return _upright();
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  void _upright() {
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  void _setDim(bool dim) {
    setState(() => _dim = dim);
    _tell('dim', dim);
    SystemChrome.setEnabledSystemUIMode(dim ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
    return Scaffold(
      appBar: AppBar(
        title: const Text('YouTube (test)'),
        actions: [
          if (session != null)
            IconButton(
              key: const Key('yt-browse'),
              tooltip: _browsing ? 'Now playing' : 'Search and lists',
              icon: Icon(_browsing ? Icons.music_video_rounded : Icons.search_rounded),
              onPressed: () => setState(() => _browsing = !_browsing),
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
            onSelected: (v) => v == 'export' ? _export() : _import(),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'export', child: Text('Export lists')),
              PopupMenuItem(value: 'import', child: Text('Import lists')),
            ],
          ),
        ],
      ),
      body: session != null && !_browsing
          ? NowPlayingView(
              session: session,
              header: _lists.isEmpty
                  ? null
                  : Center(
                      child: OutlinedButton.icon(
                        key: const Key('yt-lists'),
                        onPressed: _chooseList,
                        icon: const Icon(Icons.queue_music_rounded),
                        label: Text(_current ?? 'Lists', maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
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
            )
          : Column(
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
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(children: [
              ChoiceChip(label: const Text('Videos'), selected: !_playlists, onSelected: (_) => setState(() => _playlists = false)),
              const SizedBox(width: 8),
              ChoiceChip(label: const Text('Playlists'), selected: _playlists, onSelected: (_) => setState(() => _playlists = true)),
              // The saved lists, a tap away.
              for (final list in _lists) ...[
                const SizedBox(width: 8),
                ActionChip(
                  avatar: Icon(list.name == _current ? Icons.equalizer_rounded : Icons.playlist_play_rounded, size: 18),
                  label: Text(list.name),
                  onPressed: () => _playList(list),
                ),
              ],
            ]),
          ),
          if (_askKey)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Searching needs a free YouTube key (pasted links play without one). At console.cloud.google.com: make a project, switch on "YouTube Data API v3", then Credentials > Create credentials > API key.', style: theme.textTheme.bodySmall),
                  Row(children: [
                    Expanded(child: TextField(key: const Key('yt-key'), controller: _keyInput, obscureText: true, decoration: const InputDecoration(labelText: 'API key'), onSubmitted: (_) => _saveKey())),
                    TextButton(onPressed: _saveKey, child: const Text('Save')),
                  ]),
                ],
              ),
            ),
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
            ]),
          ],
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
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
