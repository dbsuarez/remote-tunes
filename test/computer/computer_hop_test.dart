import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/core/computer_hop.dart';

void main() {
  test('the jump carries the digits and the way back', () {
    final link = const ComputerHop(code: '012345', back: 'https://example.github.io/remote-tunes/').linkTo('http://192.168.1.5:8737');
    expect(link, startsWith('http://192.168.1.5:8737/#/hop?'));
    final there = ComputerHop.fromFragment(Uri.parse(link).fragment)!;
    expect(there.code, '012345');
    expect(there.back, 'https://example.github.io/remote-tunes/');
  });

  test('anything else is no jump, and only a secure page is gone back to', () {
    expect(ComputerHop.fromFragment('/pair?v=1'), isNull);
    expect(ComputerHop.fromFragment('/hop?c=12'), isNull);
    expect(ComputerHop.fromFragment('/hop?c=123456&b=javascript%3Aalert(1)')!.back, isNull);
  });
}
