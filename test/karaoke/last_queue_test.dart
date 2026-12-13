import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_reservations.dart';
import 'package:remote_tunes/features/karaoke/last_queue.dart';
import 'package:remote_tunes/features/karaoke/party_rules.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a queue is kept with who asked and what was put first, and comes back behind what waits now', () async {
    final r = KaraokeReservations()
      ..reserve('/a.kar', by: 'Ana')
      ..reserve('/b.kar')
      ..reserveFirst('/c.kar', by: 'Ben');
    await LastQueue.keep(r);
    final kept = await LastQueue.read();
    expect(kept!.entries.map((e) => e.path), ['/c.kar', '/a.kar', '/b.kar']);

    final again = KaraokeReservations()..reserve('/b.kar');
    expect(again.putBack(kept.entries), 2, reason: '/b.kar waits already');
    expect(again.items, ['/c.kar', '/b.kar', '/a.kar'], reason: 'the one put first stays first');
    expect(again.singerOf('/a.kar'), 'Ana');
    expect(again.singerOf('/c.kar'), 'Ben');
  });

  test('a duet comes back with its partner', () async {
    final r = KaraokeReservations()
      ..reserve('/a.kar', by: 'Ana')
      ..reserve('/b.kar');
    r.setPartner('/a.kar', 'Ben');
    await LastQueue.keep(r);
    final again = KaraokeReservations()..putBack((await LastQueue.read())!.entries);
    expect(again.partnerOf('/a.kar'), 'Ben');
    expect(again.whoOf('/a.kar', 'Host'), contains('Ben'));
    expect(again.partnerOf('/b.kar'), isNull);
  });

  test('an empty list takes the kept queue away; one older than a day is not offered and is let go', () async {
    final r = KaraokeReservations()..reserve('/a.kar');
    await LastQueue.keep(r);
    r.clear();
    await LastQueue.keep(r);
    expect(await LastQueue.read(), isNull);

    r.reserve('/a.kar');
    await LastQueue.keep(r, now: DateTime.now().subtract(const Duration(hours: 25)));
    expect(await LastQueue.read(), isNull);
    expect((await SharedPreferences.getInstance()).getString(LastQueue.key), isNull);
  });

  test('the setting for the last queue is kept', () async {
    final rules = PartyRules(reservations: KaraokeReservations())..lastQueue = LastQueueMode.never;
    await rules.save();
    final again = PartyRules(reservations: KaraokeReservations());
    await again.load();
    expect(again.lastQueue, LastQueueMode.never);
  });
}
