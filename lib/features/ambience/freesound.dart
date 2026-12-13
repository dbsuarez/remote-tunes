/// Searching freesound.org for sounds, with the owner's own free API key, and the link to search
/// Pixabay in the browser.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import '../../core/plain_error.dart';

/// Where a free key is asked for.
final freesoundKeyPage = Uri.parse('https://freesound.org/apiv2/apply/');

/// Pixabay's own search of its sound effects; it has no search for apps.
Uri pixabaySearch(String words) {
  final q = words.trim();
  return Uri.parse('https://pixabay.com/sound-effects/${q.isEmpty ? '' : 'search/${Uri.encodeComponent(q)}/'}');
}

/// One sound found on Freesound.
class FoundSound {
  const FoundSound(
      {required this.id, required this.name, required this.by, required this.license, required this.seconds, required this.preview});

  final int id;
  final String name;

  /// Who uploaded it.
  final String by;

  /// The licence in short: CC0, CC BY...
  final String license;
  final double seconds;

  /// The MP3 copy that can be played and downloaded with a key alone.
  final Uri preview;

  /// What to keep with the sound, to credit it.
  String get credit => '"$name" by $by, from Freesound (https://freesound.org/s/$id/), $license';

  static FoundSound? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'], name = j['name'], by = j['username'], previews = j['previews'];
    if (id is! int || name is! String || by is! String || previews is! Map) return null;
    final url = Uri.tryParse('${previews['preview-hq-mp3'] ?? ''}');
    // Only Freesound's own files, over a safe connection.
    if (url == null || url.scheme != 'https' || !(url.host == 'freesound.org' || url.host.endsWith('.freesound.org'))) return null;
    return FoundSound(
      id: id,
      name: name,
      by: by,
      license: shortLicense('${j['license'] ?? ''}'),
      seconds: j['duration'] is num ? (j['duration'] as num).toDouble() : 0,
      preview: url,
    );
  }
}

/// A licence, given as its web address or its name, in short.
String shortLicense(String license) {
  final l = license.toLowerCase();
  if (l.contains('zero') || l.contains('creative commons 0')) return 'CC0';
  if (l.contains('by-nc') || l.contains('noncommercial')) return 'CC BY-NC';
  if (l.contains('sampling')) return 'Sampling+';
  if (l.contains('/by/') || l == 'attribution') return 'CC BY';
  return license.isEmpty ? 'licence not given' : license;
}

class FreesoundException implements Exception, PlainError {
  const FreesoundException(this.message, {this.badKey = false});
  @override
  final String message;

  /// The key was refused.
  final bool badKey;

  @override
  String toString() => message;
}

typedef FoundPage = ({List<FoundSound> sounds, bool more});

class FreesoundClient {
  FreesoundClient([http.Client? client, this.stall = const Duration(seconds: 30)]) : _client = client ?? http.Client();

  final http.Client _client;

  /// How long a download may bring nothing before it is given up; a slow one that goes on is waited for.
  final Duration stall;

  /// The most a preview is expected to weigh; anything far past it is refused.
  static const _largest = 80 * 1024 * 1024;

  /// Page [page] (from 1) of the sounds matching [words]; [long] leaves out those under 10 seconds.
  Future<FoundPage> search(String key, String words, {int page = 1, bool long = true}) async {
    final response = await _get(
      Uri.https('freesound.org', '/apiv2/search/text/', {
        'query': words.trim(),
        'fields': 'id,name,username,license,duration,previews',
        if (long) 'filter': 'duration:[10 TO *]',
        'page_size': '30',
        'page': '$page',
      }),
      // In the header, so the key is in no address that could be shown or logged.
      headers: {'Authorization': 'Token ${key.trim()}'},
    );
    Object? j;
    try {
      j = jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      j = null;
    }
    if (j is! Map || j['results'] is! List) throw const FreesoundException('Freesound answered with something unexpected.');
    return (
      sounds: [
        for (final r in j['results'] as List)
          if (FoundSound.fromJson(r) case final s?) s,
      ],
      more: j['next'] is String,
    );
  }

  /// The preview's audio. It needs no key.
  Future<Uint8List> download(FoundSound sound) async {
    const failed = FreesoundException("That sound couldn't be downloaded. Check the connection and try again.");
    final bytes = BytesBuilder(copy: false);
    try {
      final response = await _client.send(http.Request('GET', sound.preview)).timeout(stall);
      if (response.statusCode != 200) throw failed;
      await for (final part in response.stream.timeout(stall)) {
        bytes.add(part);
        if (bytes.length > _largest) throw failed;
      }
    } catch (_) {
      throw failed;
    }
    if (bytes.isEmpty) throw failed;
    return bytes.takeBytes();
  }

  Future<http.Response> _get(Uri url, {Map<String, String>? headers}) async {
    final http.Response response;
    try {
      response = await _client.get(url, headers: headers).timeout(const Duration(seconds: 20));
    } catch (_) {
      throw const FreesoundException("Couldn't reach Freesound. Check the connection.");
    }
    return switch (response.statusCode) {
      200 => response,
      401 || 403 => throw const FreesoundException("Freesound didn't accept the key.", badKey: true),
      429 => throw const FreesoundException('Too many searches just now. Try again in a minute.'),
      final code => throw FreesoundException('Freesound answered $code. Try again later.'),
    };
  }
}
