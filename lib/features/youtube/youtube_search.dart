/// Searching YouTube with its official Data API and the user's own free key (kept on this phone only). No sign-in.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;
import '../tv/tv_log.dart';

/// Where the owner's key is kept.
const ytKeyKey = 'rt.youtube.key';

class YtResult {
  const YtResult({required this.title, required this.channel, this.videoId, this.playlistId, this.thumbnail});

  final String title;
  final String channel;
  final String? videoId;
  final String? playlistId;
  final String? thumbnail;
}

class YtProblem implements Exception {
  const YtProblem(this.message);
  final String message;
}

class YouTubeSearch {
  YouTubeSearch(this.key, {http.Client? client}) : _http = client ?? http.Client();

  final String key;
  final http.Client _http;

  /// The service sends names as they would be written in a web page.
  static String _plain(String s) => s
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&amp;', '&');

  Future<List<YtResult>> find(String words, {required bool playlists}) async {
    final uri = Uri.https('www.googleapis.com', '/youtube/v3/search', {
      'part': 'snippet',
      'q': words,
      'type': playlists ? 'playlist' : 'video',
      // Only videos that may be played inside an app.
      if (!playlists) 'videoEmbeddable': 'true',
      'maxResults': '25',
      'key': key,
    });
    final items = (await _ask(uri))['items'];
    return [
      for (final item in items is List ? items : const [])
        if (item is Map && item['id'] is Map && item['snippet'] is Map)
          YtResult(
            title: _plain('${item['snippet']['title'] ?? ''}'),
            channel: _plain('${item['snippet']['channelTitle'] ?? ''}'),
            videoId: item['id']['videoId'] as String?,
            playlistId: item['id']['playlistId'] as String?,
            thumbnail: (item['snippet']['thumbnails'] as Map?)?['default']?['url'] as String?,
          ),
    ];
  }

  /// The videos of a playlist, in order (the first 200: the most the player takes at once).
  Future<List<String>> videosOf(String playlistId) async {
    final ids = <String>[];
    String? page;
    do {
      final body = await _ask(Uri.https('www.googleapis.com', '/youtube/v3/playlistItems', {
        'part': 'contentDetails',
        'playlistId': playlistId,
        'maxResults': '50',
        'key': key,
        if (page != null) 'pageToken': page,
      }));
      final items = body['items'];
      for (final item in items is List ? items : const []) {
        final id = item is Map && item['contentDetails'] is Map ? item['contentDetails']['videoId'] : null;
        if (id is String) ids.add(id);
      }
      page = body['nextPageToken'] as String?;
    } while (page != null && ids.length < 200);
    return ids.take(200).toList();
  }

  /// Whether YouTube takes the key (hardly uses any of what a key may ask in a day). Throws a [YtProblem] that says why not.
  Future<void> check() => _ask(Uri.https('www.googleapis.com', '/youtube/v3/videos', {'part': 'id', 'id': 'jNQXAC9IVRw', 'key': key}));

  Future<Map<dynamic, dynamic>> _ask(Uri uri) async {
    final http.Response response;
    try {
      response = await _http.get(uri).timeout(const Duration(seconds: 15));
    } catch (e) {
      logProblem('YouTube: asking', e);
      throw const YtProblem('YouTube could not be reached. Check the internet connection.');
    }
    Object? body;
    try {
      body = jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {}
    if (response.statusCode != 200) {
      final text = response.body;
      throw YtProblem(text.contains('quotaExceeded')
          ? 'Your key has used up its searches for today. Pasted links still play.'
          : (response.statusCode == 400 || response.statusCode == 403)
              ? 'YouTube did not accept the key. Check it, and that "YouTube Data API v3" is switched on for it.'
              : 'YouTube answered with an error (${response.statusCode}).');
    }
    return body is Map ? body : const {};
  }
}
