/// The QR a phone shows to share its songs and extras with a phone nearby: where its copy server is, its key, and its name.
/// Text form: `rtshare:http://192.168.1.5:40123?k=<key>&n=<name>`.
library;

class ShareQr {
  const ShareQr({required this.base, required this.key, required this.name});

  /// `http://<ipv4>:<port>`.
  final String base;
  final String key;
  final String name;

  static const _scheme = 'rtshare:';

  String encode() => '$_scheme$base?${Uri(queryParameters: {'k': key, 'n': name}).query}';

  /// The share in [raw], or null when it is something else (a Player's pairing QR, a web address…).
  static ShareQr? parse(String raw) {
    if (!raw.startsWith(_scheme)) return null;
    final uri = Uri.tryParse(raw.substring(_scheme.length));
    if (uri == null || uri.scheme != 'http' || uri.host.isEmpty || !uri.hasPort) return null;
    final port = uri.port;
    if (port < 1 || port > 65535) return null;
    final key = uri.queryParameters['k'];
    if (key == null || key.isEmpty) return null;
    return ShareQr(base: 'http://${uri.host}:$port', key: key, name: uri.queryParameters['n'] ?? '');
  }
}
