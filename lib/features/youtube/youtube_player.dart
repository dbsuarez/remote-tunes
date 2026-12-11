/// YouTube's own player (the IFrame player, in a web view). It is the permitted way of playing a video inside another
/// app: the player stays on show, and the video pauses when the screen goes off.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../core/models/enums.dart';
import '../player/playback_log.dart';
import '../tv/tv_log.dart';

/// What to play: videos in order (from [start]), or one of YouTube's playlists.
class YtRequest {
  const YtRequest({this.videos = const [], this.playlist, this.start = 0, this.at = 0, this.paused = false});

  final List<String> videos;
  final String? playlist;
  final int start;

  /// Seconds into that video, and whether to wait there rather than play (for videos).
  final int at;
  final bool paused;

  static final _id = RegExp(r'^[\w-]{11}$');

  /// A YouTube link as it is copied or shared (null: it is not one).
  static YtRequest? fromLink(String text) {
    var t = text.trim();
    if (t.contains(' ') || !t.contains('.')) return null;
    if (!t.startsWith('http')) t = 'https://$t';
    final u = Uri.tryParse(t);
    if (u == null) return null;
    final host = u.host.replaceFirst(RegExp(r'^(www|m|music)\.'), '');
    if (host != 'youtube.com' && host != 'youtu.be') return null;
    final video = host == 'youtu.be'
        ? u.pathSegments.firstOrNull
        : u.queryParameters['v'] ?? (u.pathSegments.length > 1 && const ['shorts', 'embed', 'live'].contains(u.pathSegments.first) ? u.pathSegments[1] : null);
    final list = u.queryParameters['list'];
    if (list != null && list.isNotEmpty) return YtRequest(playlist: list);
    return video != null && _id.hasMatch(video) ? YtRequest(videos: [video]) : null;
  }
}

/// The video in the YouTube app or the browser (for one that may not be played inside this app).
Future<void> openInYouTube(String id) => launchUrl(Uri.parse('https://www.youtube.com/watch?v=$id'), mode: LaunchMode.externalApplication);

/// What the player says: where it is, or why a video could not be played. [videos] comes only when the list changed.
class YtEvent {
  const YtEvent({this.title, this.author, this.videoId, this.problem, this.position, this.duration, this.isPlaying, this.index, this.videos, this.ended = false, this.code});

  /// The video has come to its end.
  final bool ended;

  /// The player's number of the [problem], when it is the player's.
  final int? code;

  final String? title;
  final String? author;
  final String? videoId;
  final String? problem;
  final int? position;
  final int? duration;
  final bool? isPlaying;
  final int? index;
  final List<String>? videos;
}

/// The player's error number in plain words.
String ytProblemFor(Object error, {required bool asPlaylist}) {
  if (asPlaylist && error == 2) {
    return "YouTube's player would not load this playlist. With a key (the key button), the app reads its songs itself.";
  }
  if (error == 101 || error == 150 || error == 153) return 'The owner of this video does not let other apps play it.';
  return 'YouTube could not play this video (code $error).';
}

abstract class YtPlayer {
  Widget get view;
  Stream<YtEvent> get events;
  Future<void> load(YtRequest request);
  Future<void> play();
  Future<void> pause();
  Future<void> next();
  Future<void> previous();
  Future<void> playAt(int index);
  Future<void> seek(int seconds);

  /// 0.0–1.0
  Future<void> setVolume(double volume);
  Future<void> setSpeed(double speed);
  Future<void> setRepeat(RepeatMode mode);
  void dispose();
}

/// The page the web view shows. YouTube asks apps to say who they are with an address made of their package name.
const _origin = 'https://com.remotetunes.remote_tunes';

const _page = '''
<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="referrer" content="strict-origin-when-cross-origin">
<style>html,body,#p{margin:0;padding:0;background:#000;width:100%;height:100%;overflow:hidden}</style></head>
<body><div id="p"></div><script src="https://www.youtube.com/iframe_api" onerror="console.log('YouTube script not reachable')"></script><script>
var player, ready = false, wanted = null, loop = false, once = false, sent = '';
function say(m) { RemoteTunes.postMessage(JSON.stringify(m)); }
// Where the player is, for the app's own Now Playing screen.
function tell() {
  if (!ready || !player.getVideoData) return;
  var d = player.getVideoData() || {};
  if (!d.video_id) return;
  var s = player.getPlayerState(), list = player.getPlaylist() || [d.video_id];
  var m = {id: d.video_id, title: d.title, by: d.author, t: Math.floor(player.getCurrentTime() || 0),
    d: Math.floor(player.getDuration() || 0), on: s === 1 || s === 3, i: Math.max(0, player.getPlaylistIndex()), over: s === 0};
  if (list.join() !== sent) { sent = list.join(); m.list = list; }
  say(m);
}
// "This one again": the player has no such thing, and moves down a list as soon as a video ends, so go back just before.
function again() {
  if (!once || player.getPlayerState() !== 1) return;
  var d = player.getDuration();
  if (d > 0 && d - player.getCurrentTime() < 0.7) player.seekTo(0, true);
}
// Captions are off when a video begins: YouTube only lets them be asked for, so they are taken away as they come. One turned on by
// hand later, with the CC button, stays.
var quietId = '', quietAt = 0;
function quiet() {
  var id = (player.getVideoData() || {}).video_id || '', now = Date.now();
  if (id !== quietId) { quietId = id; quietAt = now; }
  if (now - quietAt > 6000) return;
  try { player.unloadModule('captions'); player.unloadModule('cc'); } catch (e) {}
}
function onYouTubeIframeAPIReady() {
  player = new YT.Player('p', {
    width: '100%', height: '100%',
    playerVars: {playsinline: 1, rel: 0, origin: '$_origin'},
    events: {
      onReady: function () { ready = true; say({ready: true}); setInterval(tell, 500); setInterval(again, 250); if (wanted) play(wanted); },
      onStateChange: function (e) {
        // A list forgets that it repeats when it is loaded.
        if (e.data === 1) { player.setLoop(loop); quiet(); }
        tell();
      },
      onApiChange: function () { quiet(); },
      onError: function (e) {
        var d = player.getVideoData() || {};
        say({error: e.data, id: d.video_id || ''});
        // One that cannot be played must not end a list: move on, unless the player already has.
        var at = player.getPlaylistIndex(), all = player.getPlaylist() || [];
        if (at >= 0 && at < all.length - 1) setTimeout(function () { if (player.getPlaylistIndex() === at) player.nextVideo(); }, 2500);
      }
    }
  });
}
function play(r) {
  if (!ready) { wanted = r; return; }
  sent = '';
  if (r.playlist) player.loadPlaylist({listType: 'playlist', list: r.playlist});
  else if (r.paused) player.cuePlaylist(r.videos, r.start, r.at);
  else player.loadPlaylist(r.videos, r.start, r.at);
}
</script></body></html>
''';

/// What the page is asked before it is ready is kept and said once it is (the last of each kind). Android runs a script on a page
/// that is still loading without a word of complaint, and the order is lost: on a slow TV box the list then never played.
class YtOrders {
  YtOrders(this._run);

  final Future<void> Function(String script) _run;
  final _kept = <String, String>{};
  bool ready = false;

  Future<void> say(String kind, String script) async {
    if (ready) return _run(script);
    _kept
      ..remove(kind)
      ..[kind] = script;
  }

  Future<void> opened() async {
    if (ready) return;
    ready = true;
    for (final script in _kept.values.toList()) {
      await _run(script);
    }
    _kept.clear();
  }
}

class WebViewYtPlayer implements YtPlayer {
  WebViewYtPlayer() {
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..addJavaScriptChannel('RemoteTunes', onMessageReceived: (m) => _heard(m.message))
      ..setNavigationDelegate(NavigationDelegate(onNavigationRequest: (r) {
        // A tap on YouTube's logo or a title belongs in the YouTube app, not in this box.
        if (!r.isMainFrame || r.url.startsWith(_origin) || r.url.startsWith('data:') || r.url == 'about:blank') return NavigationDecision.navigate;
        unawaited(launchUrl(Uri.parse(r.url), mode: LaunchMode.externalApplication));
        return NavigationDecision.prevent;
      }));
    final android = _web.platform;
    if (android is AndroidWebViewController) {
      android.setMediaPlaybackRequiresUserGesture(false);
      android.setOnConsoleMessage((m) {
        _lastLog = m.message;
        // YouTube's page talks a lot: only its first errors are kept.
        if (m.level == JavaScriptLogLevel.error && _errors++ < 8) _note(m.message);
      });
    }
    _web.loadHtmlString(_page, baseUrl: _origin);
  }

  late final _orders = YtOrders(_run);

  /// A page that says nothing for 15 seconds did not start (an old web view on a TV box, no internet, YouTube refusing): say so
  /// on screen with what the page last said and the web view's version, instead of a black screen that never explains itself.
  Timer? _watchdog;
  String _lastLog = '';
  int _errors = 0;

  /// For Send log (addresses are left out: they are long).
  static void _note(String what) {
    final clean = what.replaceAll(RegExp(r'https?://\S+'), '(address)');
    PlaybackLog.add('youtube: ${clean.length > 140 ? clean.substring(0, 140) : clean}');
  }

  bool _spoke = false;

  Future<void> _silent() async {
    if (_spoke || _events.isClosed) return;
    var agent = '';
    try {
      agent = '${await _web.runJavaScriptReturningResult('navigator.userAgent')}';
    } catch (_) {}
    if (_spoke || _events.isClosed) return;
    final chrome = RegExp(r'Chrome/(\d+)').firstMatch(agent)?.group(1);
    final bits = [_orders.ready ? 'the player opened but no video began' : 'the player did not open', if (chrome != null) 'web view $chrome', if (_lastLog.isNotEmpty) _lastLog];
    _events.add(YtEvent(problem: 'YouTube did not start on this screen (${bits.join(', ')}).'));
  }

  late final WebViewController _web;
  final _events = StreamController<YtEvent>.broadcast();

  /// Whether YouTube was asked for one of its playlists (rather than given the videos).
  bool _asPlaylist = false;

  void _heard(String message) {
    final m = jsonDecode(message);
    if (m is! Map || _events.isClosed) return;
    if (m['ready'] == true) {
      _note('the player is ready');
      unawaited(_orders.opened());
      return;
    }
    _spoke = true;
    _watchdog?.cancel();
    final error = m['error'];
    _events.add(YtEvent(
      title: m['title'] as String?,
      author: m['by'] as String?,
      videoId: m['id'] as String?,
      position: (m['t'] as num?)?.toInt(),
      duration: (m['d'] as num?)?.toInt(),
      isPlaying: m['on'] as bool?,
      index: (m['i'] as num?)?.toInt(),
      videos: (m['list'] as List?)?.cast<String>(),
      ended: m['over'] == true,
      code: error is num ? error.toInt() : null,
      problem: error == null ? null : ytProblemFor(error, asPlaylist: _asPlaylist),
    ));
  }

  Future<void> _run(String script) async {
    try {
      await _web.runJavaScript(script);
    } catch (e) {
      logProblem('YouTube: an order to the player', e);
      // The page is still loading.
    }
  }

  @override
  late final Widget view = WebViewWidget(controller: _web);

  @override
  Stream<YtEvent> get events => _events.stream;

  @override
  Future<void> load(YtRequest r) async {
    _asPlaylist = r.playlist != null;
    final script = 'play(${jsonEncode({'videos': r.videos, 'playlist': r.playlist, 'start': r.start, 'at': r.at, 'paused': r.paused})})';
    if (!_spoke) {
      _watchdog?.cancel();
      _watchdog = Timer(const Duration(seconds: 15), _silent);
    }
    _note('asked for ${r.playlist != null ? 'a playlist' : '${r.videos.length} videos'} (the player is ${_orders.ready ? 'ready' : 'not ready yet'})');
    await _orders.say('load', script);
  }

  @override
  Future<void> play() => _run('player && player.playVideo && player.playVideo()');

  @override
  Future<void> pause() => _run('player && player.pauseVideo && player.pauseVideo()');

  @override
  Future<void> playAt(int index) => _run('player && player.playVideoAt && player.playVideoAt($index)');

  @override
  Future<void> seek(int seconds) => _run('player && player.seekTo && player.seekTo($seconds, true)');

  @override
  Future<void> setVolume(double volume) => _run('player && player.setVolume && player.setVolume(${(volume * 100).round()})');

  @override
  Future<void> setSpeed(double speed) => _run('player && player.setPlaybackRate && player.setPlaybackRate($speed)');

  @override
  Future<void> setRepeat(RepeatMode mode) =>
      _orders.say('repeat', 'loop = ${mode == RepeatMode.queue}; once = ${mode == RepeatMode.one}; player && player.setLoop && player.setLoop(loop)');

  @override
  Future<void> next() => _run('player && player.nextVideo && player.nextVideo()');

  @override
  Future<void> previous() => _run('player && player.previousVideo && player.previousVideo()');

  @override
  void dispose() {
    _watchdog?.cancel();
    unawaited(_run('player && player.stopVideo && player.stopVideo()'));
    unawaited(_web.loadRequest(Uri.parse('about:blank')));
    _events.close();
  }
}
