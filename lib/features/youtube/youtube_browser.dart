/// YouTube's own mobile site, in a window of the app: search and browse as in any browser. A tap on a video does not
/// play it there: the video opens in the app's player. A playlist or a channel being looked at can be saved as a list.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Where the browser is, as the page says (what the bar under it works from).
class YtPage {
  const YtPage({required this.url, this.title = '', this.canonical = '', this.channel = ''});

  final String url;
  final String title;
  final String canonical;

  /// The channel's id, when the page is a channel's.
  final String channel;

  static final _channelId = RegExp(r'^UC[\w-]{22}$');

  /// The YouTube playlist this page is (null: it is not a playlist page).
  String? get playlistId {
    final u = Uri.tryParse(canonical.isEmpty ? url : canonical) ?? Uri.tryParse(url);
    if (u == null || u.path != '/playlist') return null;
    final id = u.queryParameters['list'];
    return id == null || id.isEmpty ? null : id;
  }

  /// The channel's uploads, newest first: its playlist is its id with "UU" in place of "UC".
  String? get uploadsId => _channelId.hasMatch(channel) ? 'UU${channel.substring(2)}' : null;

  bool get savable => playlistId != null || uploadsId != null;

  /// A name for a list made of this page.
  String get name => title.replaceFirst(RegExp(r'\s*-\s*YouTube$'), '').trim();

  factory YtPage.fromJson(Map<dynamic, dynamic> m) => YtPage(
        url: '${m['page']}',
        title: '${m['title'] ?? ''}',
        canonical: '${m['canonical'] ?? ''}',
        channel: '${m['channel'] ?? ''}',
      );
}

abstract class YtBrowser {
  Widget get view;

  /// The ids of videos tapped.
  Stream<String> get opened;

  /// Each page the browser comes to.
  Stream<YtPage> get pages;

  /// Goes back a page in the browser (false: there was none).
  Future<bool> back();
  void dispose();
}

/// Runs in every page: catches a tap on a video before the page does, and tells where the page is.
const ytBrowserScript = r'''
(function () {
  if (window.__rt) return;
  window.__rt = 1;
  function say(m) { RemoteTunesBrowser.postMessage(JSON.stringify(m)); }
  function idOf(href) {
    try {
      var u = new URL(href, location.href), h = u.hostname.replace(/^(www|m|music)\./, '');
      if (h === 'youtu.be') return u.pathname.slice(1, 12);
      if (h !== 'youtube.com') return null;
      if (u.pathname === '/watch') return u.searchParams.get('v');
      var m = u.pathname.match(/^\/(shorts|live|embed)\/([\w-]{11})/);
      return m ? m[2] : null;
    } catch (e) { return null; }
  }
  document.addEventListener('click', function (e) {
    var a = e.target && e.target.closest ? e.target.closest('a[href]') : null;
    var id = a && idOf(a.href);
    if (!id) return;
    e.preventDefault();
    e.stopPropagation();
    e.stopImmediatePropagation();
    say({open: id});
  }, true);
  var last = '';
  function look() {
    if (location.href === last) return;
    last = location.href;
    var id = idOf(location.href);
    if (id) {
      document.querySelectorAll('video').forEach(function (v) { v.pause(); });
      say({open: id});
      history.back();
      return;
    }
    var c = document.querySelector('link[rel=canonical]'), ch = document.querySelector('meta[itemprop=channelId]'),
        t = document.querySelector('meta[property="og:title"]');
    say({page: location.href, title: (t && t.content) || document.title, canonical: c ? c.href : '', channel: ch ? ch.content : ''});
  }
  setInterval(look, 400);
  look();
})();
''';

class WebViewYtBrowser implements YtBrowser {
  WebViewYtBrowser() {
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..addJavaScriptChannel('RemoteTunesBrowser', onMessageReceived: (m) => _heard(m.message))
      ..setNavigationDelegate(NavigationDelegate(
        onPageFinished: (_) => unawaited(_web.runJavaScript(ytBrowserScript).catchError((Object _) {})),
        onNavigationRequest: (r) {
          final host = Uri.tryParse(r.url)?.host ?? '';
          // Anything that is not YouTube or Google's sign-in and consent pages goes to the phone's own browser.
          if (!r.isMainFrame || host.isEmpty || host.endsWith('youtube.com') || host.endsWith('google.com') || host.endsWith('youtu.be')) {
            return NavigationDecision.navigate;
          }
          unawaited(launchUrl(Uri.parse(r.url), mode: LaunchMode.externalApplication));
          return NavigationDecision.prevent;
        },
      ))
      ..loadRequest(Uri.parse('https://m.youtube.com/'));
  }

  late final WebViewController _web;
  final _opened = StreamController<String>.broadcast();
  final _pages = StreamController<YtPage>.broadcast();

  void _heard(String message) {
    final m = jsonDecode(message);
    if (m is! Map) return;
    if (m['open'] is String && !_opened.isClosed) _opened.add(m['open'] as String);
    if (m['page'] != null && !_pages.isClosed) _pages.add(YtPage.fromJson(m));
  }

  @override
  late final Widget view = WebViewWidget(controller: _web);

  @override
  Stream<String> get opened => _opened.stream;

  @override
  Stream<YtPage> get pages => _pages.stream;

  @override
  Future<bool> back() async {
    if (!await _web.canGoBack()) return false;
    await _web.goBack();
    return true;
  }

  @override
  void dispose() {
    _opened.close();
    _pages.close();
  }
}
