import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/core/pairing_qr.dart';
import 'package:remote_tunes/features/share/share_qr.dart';

void main() {
  test('a share QR goes and comes back whole', () {
    const qr = ShareQr(base: 'http://192.168.1.5:40123', key: 'a-b_c', name: "Dan's phone");
    final back = ShareQr.parse(qr.encode())!;
    expect((back.base, back.key, back.name), ('http://192.168.1.5:40123', 'a-b_c', "Dan's phone"));
  });

  test('anything else is not a share', () {
    expect(ShareQr.parse('https://x'), isNull);
    expect(ShareQr.parse('rtshare:http://1.2.3.4:99999?k=a&n=b'), isNull);
    expect(ShareQr.parse('rtshare:http://1.2.3.4:80?n=b'), isNull, reason: 'no key');
    expect(ShareQr.parse('rtshare:ftp://1.2.3.4:80?k=a&n=b'), isNull);
    final pairing = const PairingQr(ticket: 't', host: '1.2.3.4', port: 5000, playerName: 'Player').encode();
    expect(ShareQr.parse(pairing), isNull);
  });
}
