/// Talking to the phone that served this page (see features/computer/computer_server.dart). The browser
/// keeps the pairing in a cookie of its own, so songs and covers need nothing in their addresses.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/protocol/library_models.dart';
import '../../features/cloud/cloud_models.dart';

class PhoneApi {
  PhoneApi(this.origin, {http.Client? client}) : _http = client ?? http.Client();

  /// `http://192.168.1.5:8737`: the address the page itself was opened at.
  final String origin;
  final http.Client _http;

  static const wait = Duration(seconds: 20);

  String get base => '$origin/phone';

  Uri _at(String path) => Uri.parse('$base/$path');

  /// The address of one of the phone's web sockets (the browser sends the pairing cookie with it).
  Uri socket(String path) => _at(path).replace(scheme: 'ws');

  static Map<String, dynamic>? _object(http.Response r) {
    try {
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      return j is Map<String, dynamic> ? j : null;
    } catch (_) {
      return null;
    }
  }

  /// The phone's name and whether this browser is paired already. Null when the page was not served by a phone.
  Future<({String name, bool paired, bool cloud})?> hello({Duration timeout = const Duration(seconds: 3)}) async {
    try {
      final r = await _http.get(_at('hello')).timeout(timeout);
      final j = r.statusCode == 200 ? _object(r) : null;
      if (j == null || j['app'] != 'remotetunes') return null;
      return (name: '${j['name'] ?? 'your phone'}', paired: j['paired'] == true, cloud: j['cloud'] == true);
    } catch (_) {
      return null;
    }
  }

  /// Null when paired; otherwise what to tell the person.
  Future<String?> pair(String code) async {
    try {
      final r = await _http.post(_at('pair'), body: jsonEncode({'code': code})).timeout(wait);
      if (r.statusCode == 200) return null;
      return '${_object(r)?['error'] ?? 'The phone did not accept that.'}';
    } catch (_) {
      return unreachable;
    }
  }

  static const unreachable = 'The phone does not answer. Is "Play on a computer" still on, on the same Wi-Fi?';

  /// The phone's songs and playlists; null when this browser has to pair again.
  Future<CloudCatalog?> library() async {
    final r = await _http.get(_at('library')).timeout(const Duration(seconds: 60));
    if (r.statusCode == 401) return null;
    if (r.statusCode != 200) throw http.ClientException('The phone answered ${r.statusCode}.');
    return CloudCatalog.fromJson(_object(r));
  }

  /// The phone's Cloud Library (it is the phone that reads the list); null when it has none.
  Future<({CloudConfig config, CloudCatalog catalog})?> cloud() async {
    final r = await _http.get(_at('cloud')).timeout(const Duration(seconds: 60));
    if (r.statusCode == 404) return null;
    final j = r.statusCode == 200 ? _object(r) : null;
    if (j == null) throw http.ClientException('The phone could not read the Cloud Library.');
    return (config: CloudConfig(publicUrl: '${j['publicUrl']}'), catalog: CloudCatalog.fromJson(j['catalog']));
  }

  Future<RemoteLyrics> lyrics(String songId) async {
    try {
      final r = await _http.get(_at('lyrics/$songId')).timeout(wait);
      final j = r.statusCode == 200 ? _object(r) : null;
      return j == null ? const RemoteLyrics(failed: true) : RemoteLyrics.fromJson(j);
    } catch (_) {
      return const RemoteLyrics(failed: true);
    }
  }
}
