/// YouTube's own player (the IFrame player, in a web view). It is the permitted way of playing a video inside another
/// app: the player stays on show, and the video pauses when the screen goes off.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

/// What to play: videos in order (from [start]), or one of YouTube's playlists.
class YtRequest {
  const YtRequest({this.videos = const [], this.playlist, this.start = 0});

  final List<String> videos;
  final String? playlist;
  final int start;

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

/// What the player says: the video it is on, or why one could not be played.
class YtEvent {
  const YtEvent({this.title, this.videoId, this.problem});

  final String? title;
  final String? videoId;
  final String? problem;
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
  Future<void> pause();
  Future<void> next();
  Future<void> previous();
  void dispose();
}

/// The page the web view shows. YouTube asks apps to say who they are with an address made of their package name.
const _origin = 'https://com.remotetunes.remote_tunes';

const _page = '''
<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="referrer" content="strict-origin-when-cross-origin">
<style>html,body,#p{margin:0;padding:0;background:#000;width:100%;height:100%;overflow:hidden}</style></head>
<body><div id="p"></div><script src="https://www.youtube.com/iframe_api"></script><script>
var player, ready = false, wanted = null;
function say(m) { RemoteTunes.postMessage(JSON.stringify(m)); }
function onYouTubeIframeAPIReady() {
  player = new YT.Player('p', {
    width: '100%', height: '100%',
    playerVars: {playsinline: 1, rel: 0, origin: '$_origin'},
    events: {
      onReady: function () { ready = true; if (wanted) play(wanted); },
      onStateChange: function () { var d = player.getVideoData(); if (d && d.video_id) say({title: d.title, id: d.video_id}); },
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
  if (r.playlist) player.loadPlaylist({listType: 'playlist', list: r.playlist});
  else player.loadPlaylist(r.videos, r.start);
}
</script></body></html>
''';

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
    if (android is AndroidWebViewController) android.setMediaPlaybackRequiresUserGesture(false);
    _web.loadHtmlString(_page, baseUrl: _origin);
  }

  late final WebViewController _web;
  final _events = StreamController<YtEvent>.broadcast();

  /// Whether YouTube was asked for one of its playlists (rather than given the videos).
  bool _asPlaylist = false;

  void _heard(String message) {
    final m = jsonDecode(message);
    if (m is! Map || _events.isClosed) return;
    final error = m['error'];
    _events.add(YtEvent(
      title: m['title'] as String?,
      videoId: m['id'] as String?,
      problem: error == null ? null : ytProblemFor(error, asPlaylist: _asPlaylist),
    ));
  }

  Future<void> _run(String script) async {
    try {
      await _web.runJavaScript(script);
    } catch (_) {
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
    final script = 'play(${jsonEncode({'videos': r.videos, 'playlist': r.playlist, 'start': r.start})})';
    for (var i = 0; i < 20; i++) {
      try {
        await _web.runJavaScript(script);
        return;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    }
  }

  @override
  Future<void> pause() => _run('player && player.pauseVideo && player.pauseVideo()');

  @override
  Future<void> next() => _run('player && player.nextVideo && player.nextVideo()');

  @override
  Future<void> previous() => _run('player && player.previousVideo && player.previousVideo()');

  @override
  void dispose() {
    unawaited(_run('player && player.stopVideo && player.stopVideo()'));
    unawaited(_web.loadRequest(Uri.parse('about:blank')));
    _events.close();
  }
}
