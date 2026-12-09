/// Searching YouTube with its official Data API and the user's own free key (kept on this phone only). No sign-in.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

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
    final http.Response response;
    try {
      response = await _http.get(uri).timeout(const Duration(seconds: 15));
    } catch (_) {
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
    final items = body is Map ? body['items'] : null;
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
}
