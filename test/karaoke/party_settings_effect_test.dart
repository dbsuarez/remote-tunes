import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_reservations.dart';
import 'package:remote_tunes/features/karaoke/party_rules.dart';
import 'package:remote_tunes/features/karaoke/party_settings.dart';
import 'package:remote_tunes/features/karaoke/stage_backdrop.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Settings, Lyrics: how the lines come in, No effect, kept and told to the stage', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var told = 0;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(onPressed: () => showPartySettings(context, PartyRules(reservations: KaraokeReservations()), onLook: () => told++), child: const Text('go')),
      ),
    ));
    await tester.tap(find.text('go'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    await tester.tap(find.byKey(const Key('st-lyrics')));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    final none = find.byKey(const Key('ps-effect-none'));
    await tester.ensureVisible(none);
    await tester.pump();
    expect(tester.widget<ChoiceChip>(find.byKey(const Key('ps-effect-fadeRise'))).selected, isTrue);
    await tester.tap(none);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(tester.widget<ChoiceChip>(none).selected, isTrue);
    late StageBackdrop kept;
    await tester.runAsync(() async => kept = await StageBackdrop.load());
    expect(kept.effect, LyricEffect.none);
    expect(told, 1);
    final hold = find.byKey(const Key('ps-hold-0'));
    await tester.ensureVisible(hold);
    await tester.pump();
    await tester.tap(hold);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    await tester.runAsync(() async => kept = await StageBackdrop.load());
    expect(kept.holdMs, 0);
    expect(kept.effect, LyricEffect.none, reason: 'the rest of the look stays');
    expect(find.byKey(const Key('ps-dim')), findsOneWidget);
  });
}
