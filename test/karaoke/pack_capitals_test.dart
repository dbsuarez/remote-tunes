import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_reservations.dart';
import 'package:remote_tunes/features/karaoke/pack_capitals.dart';
import 'package:remote_tunes/features/karaoke/party_rules.dart';
import 'package:remote_tunes/features/karaoke/party_settings.dart';
import 'package:remote_tunes/features/karaoke/song_pack.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => SongPack.current = null);

  testWidgets('the Sound settings turn the capitals of the song names off and on, at once, and keep it', (tester) async {
    final pack = SongPack.forTest([const PackSong(number: 1, title: 'dancing queen', artist: 'abba', offset: 0, packed: 0, size: 0)]);
    await pack.showCapitals(true);
    SongPack.current = pack;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(onPressed: () => showPartySettings(context, PartyRules(reservations: KaraokeReservations())), child: const Text('go')),
      ),
    ));
    await tester.tap(find.text('go'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('st-sound')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('st-sound')));
    await tester.pump();
    final tile = find.byKey(const Key('ks-pack-capitals'));
    expect(tester.widget<SwitchListTile>(tile).value, isTrue, reason: 'on from a fresh install');
    await tester.tap(tile);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);
    expect(SongPack.current!.byNumber(1)!.label, 'dancing queen - abba', reason: 'the names as the pack has them, at once');
    expect(find.byKey(const Key('ks-pack-capitals-again')), findsNothing, reason: 'nothing to make again with capitals off');
    expect((await SharedPreferences.getInstance()).getBool(packCapitalsKey), isFalse);
    await tester.tap(tile);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(SongPack.current!.byNumber(1)!.label, 'Dancing Queen - Abba');
    expect(find.byKey(const Key('ks-pack-capitals-again')), findsOneWidget);
  });
}
