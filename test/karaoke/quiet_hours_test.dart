import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_reservations.dart';
import 'package:remote_tunes/features/karaoke/karaoke_session.dart';
import 'package:remote_tunes/features/karaoke/party_rules.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'karaoke_session_test.dart' show FakeKaraokeEngine, song;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  var now = DateTime(2026, 12, 13, 23, 30);
  PartyRules rules() => PartyRules(reservations: KaraokeReservations(), now: () => now);

  test('off at first: nothing changes at night', () {
    now = DateTime(2026, 12, 13, 23, 30);
    final r = rules();
    expect(r.quietOn, isFalse);
    expect(r.volumeLimit, 1);
    expect(r.reserveProblem('Ana', 'x'), isNull);
  });

  test('on: from 10 pm to 7 am (past midnight) the songs are softer and guests cannot add songs; the host can', () {
    final r = rules()..quietOn = true;
    for (final (h, m, quiet) in [(23, 30, true), (2, 0, true), (6, 59, true), (7, 0, false), (12, 0, false), (21, 59, false), (22, 0, true)]) {
      now = DateTime(2026, 12, 13, h, m);
      expect(r.quietNow, quiet, reason: '$h:$m');
    }
    now = DateTime(2026, 12, 13, 23, 30);
    expect(r.volumeLimit, 0.4);
    expect(r.reserveProblem('Ana', 'x'), 'Quiet hours: no new songs until 7:00 am.');
    expect(r.reserveProblem('Host', 'x', isHost: true), isNull);
    r.quietNoSongs = false;
    expect(r.reserveProblem('Ana', 'x'), isNull);
  });

  test('hours within one day, and the clock text', () {
    final r = rules()
      ..quietOn = true
      ..quietFrom = 13 * 60
      ..quietTo = 15 * 60 + 30;
    now = DateTime(2026, 12, 13, 14, 0);
    expect(r.quietNow, isTrue);
    now = DateTime(2026, 12, 13, 16, 0);
    expect(r.quietNow, isFalse);
    expect(PartyRules.clock(0), '12:00 am');
    expect(PartyRules.clock(15 * 60 + 30), '3:30 pm');
  });

  test('the settings are kept', () async {
    SharedPreferences.setMockInitialValues({});
    final r = rules()
      ..quietOn = true
      ..quietFrom = 21 * 60
      ..quietVolume = 20;
    await r.save();
    final again = rules();
    await again.load();
    expect(again.quietOn, isTrue);
    expect(again.quietFrom, 21 * 60);
    expect(again.quietVolume, 20);
  });

  test('a song held to a share of its volume asks the synthesizer for that much, and follows a change', () async {
    SharedPreferences.setMockInitialValues({});
    final engine = FakeKaraokeEngine();
    final s = KaraokeSession(engine: engine, file: song(), pollEvery: const Duration(hours: 1))..limit = 0.5;
    await s.start(SoundfontChoice.bundled);
    expect(engine.calls, contains('gain 1.0'));
    await s.applyLimit(1);
    expect(engine.calls.last, 'gain 2.0');
    s.dispose();
  });
}
