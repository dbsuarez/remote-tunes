import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/tv/tv_display_server.dart';

void main() {
  test('the title card from a party message, and none when it makes no sense', () {
    final c = partyIntroOf({'number': '0042', 'title': 'Hello', 'artist': 'Adele', 'singer': 'Ana', 'ms': 6000})!;
    expect((c.number, c.title, c.artist, c.singer, c.ms), ('0042', 'Hello', 'Adele', 'Ana', 6000));
    expect(partyIntroOf({'title': 'Hello', 'ms': 6000})!.singer, '');
    expect(partyIntroOf(null), isNull);
    expect(partyIntroOf({'title': '', 'ms': 6000}), isNull);
    expect(partyIntroOf({'title': 'Hello', 'ms': 0}), isNull);
    expect(partyIntroOf({'title': 'Hello'}), isNull);
  });
}
