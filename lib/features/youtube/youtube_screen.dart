/// YouTube (a test): paste a link or search, play in YouTube's own player, and dim the screen while it plays.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'youtube_player.dart';
import 'youtube_search.dart';

const _screen = MethodChannel('remotetunes/screen');
const _kKey = 'rt.youtube.key';

class YouTubeScreen extends StatefulWidget {
  const YouTubeScreen({super.key, this.player, this.beforePlaying});

  /// What plays (a test passes a pretend one).
  final YtPlayer Function()? player;

  /// Stops the app's own music, so the two do not play over each other.
  final Future<void> Function()? beforePlaying;

  @override
  State<YouTubeScreen> createState() => _YouTubeScreenState();
}

class _YouTubeScreenState extends State<YouTubeScreen> with WidgetsBindingObserver {
  final _input = TextEditingController();
  final _keyInput = TextEditingController();
  final _box = GlobalKey();
  YtPlayer? _player;
  StreamSubscription<YtEvent>? _events;
  String _key = '';
  bool _askKey = false;
  bool _playlists = false;
  bool _busy = false;
  bool _dim = false;
  String? _problem;
  String _title = '';
  String _videoId = '';
  List<YtResult> _results = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tell('keepOn', true);
    SharedPreferences.getInstance().then((p) {
      if (mounted) _key = p.getString(_kKey) ?? '';
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tell('dim', false);
    _tell('keepOn', false);
    _events?.cancel();
    _player?.dispose();
    _input.dispose();
    _keyInput.dispose();
    super.dispose();
  }

  void _tell(String what, bool on) => unawaited(_screen.invokeMethod<void>(what, on).catchError((Object _) {}));

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // YouTube's player must be on show: with the screen off or the app left, the video pauses.
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) unawaited(_player?.pause());
  }

  Future<void> _play(YtRequest request) async {
    try {
      await widget.beforePlaying?.call();
    } catch (_) {}
    if (!mounted) return;
    if (_player == null) {
      final player = widget.player?.call() ?? WebViewYtPlayer();
      _events = player.events.listen((e) {
        if (!mounted) return;
        setState(() {
          _title = e.title ?? _title;
          _videoId = e.videoId ?? _videoId;
          _problem = e.problem;
        });
      });
      setState(() => _player = player);
    }
    setState(() => _problem = null);
    await _player!.load(request);
  }

  Future<void> _go() async {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    FocusScope.of(context).unfocus();
    final link = YtRequest.fromLink(text);
    if (link != null) return _play(link);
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
      final found = await YouTubeSearch(_key).find(text, playlists: _playlists);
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

  /// A tap on a result plays it and carries on down the list.
  Future<void> _pick(YtResult r) {
    if (r.playlistId != null) return _play(YtRequest(playlist: r.playlistId));
    final videos = [for (final x in _results) if (x.videoId != null) x.videoId!];
    return _play(YtRequest(videos: videos, start: videos.indexOf(r.videoId!)));
  }

  void _setDim(bool dim) {
    setState(() => _dim = dim);
    _tell('dim', dim);
    SystemChrome.setEnabledSystemUIMode(dim ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final player = _player;
    final video = player == null ? null : KeyedSubtree(key: _box, child: player.view);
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
          IconButton(
            tooltip: 'YouTube key',
            icon: const Icon(Icons.key_rounded),
            onPressed: () => setState(() {
              _keyInput.text = _key;
              _askKey = !_askKey;
            }),
          ),
        ],
      ),
      body: Column(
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
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(children: [
              ChoiceChip(label: const Text('Videos'), selected: !_playlists, onSelected: (_) => setState(() => _playlists = false)),
              const SizedBox(width: 8),
              ChoiceChip(label: const Text('Playlists'), selected: _playlists, onSelected: (_) => setState(() => _playlists = true)),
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
              IconButton(tooltip: 'Previous', onPressed: () => player!.previous(), icon: const Icon(Icons.skip_previous_rounded)),
              IconButton(tooltip: 'Next', onPressed: () => player!.next(), icon: const Icon(Icons.skip_next_rounded)),
              Expanded(child: Text(_title, maxLines: 2, overflow: TextOverflow.ellipsis)),
              TextButton.icon(key: const Key('yt-dim'), onPressed: () => _setDim(true), icon: const Icon(Icons.brightness_2_rounded), label: const Text('Dim')),
            ]),
          ],
          if (_busy) const LinearProgressIndicator(),
          if (_problem != null)
            ListTile(
              leading: const Icon(Icons.info_outline_rounded),
              title: Text(_problem!),
              trailing: _videoId.isEmpty || player == null
                  ? null
                  : TextButton(onPressed: () => openInYouTube(_videoId), child: const Text('Open in YouTube')),
            ),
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
                  selected: r.videoId != null && r.videoId == _videoId,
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
