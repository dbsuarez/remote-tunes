import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/player/eq/equalizer_screen.dart';
import 'package:remote_tunes/features/player/eq/sound_effects.dart';

import 'helpers/fake_audio_backend.dart';
import 'helpers/memory_eq_store.dart';

void main() {
  late FakeAudioBackend backend;
  late MemoryEqStore store;

  setUp(() {
    backend = FakeAudioBackend();
    store = MemoryEqStore();
  });

  SoundEffectsController make() => SoundEffectsController(backend: backend, store: store);

  group('the controller', () {
    test('with both at 0 nothing is attached to the sound, and the equalizer is never touched', () async {
      final fx = make();
      await fx.init();
      await fx.reapply();
      await fx.reapply();
      expect(backend.effectCalls, isEmpty, reason: 'off means no call at all');
      expect(backend.trueCalls, isEmpty);
      expect((fx.bass, fx.width), (0, 0));
    });

    test('a strength is sent as 0 to 1000, kept when let go, and applied again at the next start', () async {
      final fx = make();
      await fx.init();
      await fx.setBass(40);
      expect(backend.effectCalls.last, (bass: 400, width: 0, reverb: 0));
      await fx.setWidth(100);
      expect(backend.effectCalls.last, (bass: 400, width: 1000, reverb: 0));
      await fx.commit();
      expect(backend.trueCalls, isEmpty, reason: 'the equalizer is not asked anything');

      final next = make();
      backend.effectCalls.clear();
      await next.init();
      expect((next.bass, next.width), (40, 100));
      expect(backend.effectCalls, [(bass: 400, width: 1000, reverb: 0)]);
    });

    test('turning them off sends 0 once, and after that nothing more is asked', () async {
      final fx = make();
      await fx.init();
      await fx.setBass(30);
      await fx.setBass(0);
      expect(backend.effectCalls.last, (bass: 0, width: 0, reverb: 0));
      final calls = backend.effectCalls.length;
      await fx.reapply();
      expect(backend.effectCalls, hasLength(calls), reason: 'all off again: left alone');
    });

    test('they are applied again when asked, while on', () async {
      final fx = make();
      await fx.init();
      await fx.setBass(20);
      final calls = backend.effectCalls.length;
      await fx.reapply();
      expect(backend.effectCalls, hasLength(calls + 1));
    });

    test('a phone without one says so, and what it refuses shows as not working', () async {
      backend.effectsAvailable = (bass: true, width: false, reverb: true);
      final fx = make();
      await fx.init();
      expect((fx.bassAvailable, fx.widthAvailable), (true, false));
      await fx.setWidth(50);
      expect(fx.widthWorks, isFalse);
      expect(fx.bassWorks, isTrue);
      await fx.reset();
      expect((fx.bass, fx.width), (0, 0));
      expect(fx.widthWorks, isTrue, reason: 'off is not a failure');
    });

    test('a room sound is sent as its number, kept, and off sends 0 once', () async {
      final fx = make();
      await fx.init();
      await fx.setRoom(5);
      expect(backend.effectCalls.last, (bass: 0, width: 0, reverb: 5));
      expect(await store.read('sound_effects'), contains('"reverb":5'));
      final next = make();
      await next.init();
      expect(next.room, 5);
      await next.setRoom(0);
      expect(backend.effectCalls.last, (bass: 0, width: 0, reverb: 0));
      final calls = backend.effectCalls.length;
      await next.reapply();
      expect(backend.effectCalls, hasLength(calls), reason: 'all off again: left alone');
    });

    test('a phone without the room sound says so; a room number that does not exist is read as off', () async {
      backend.effectsAvailable = (bass: true, width: true, reverb: false);
      final fx = make();
      await fx.init();
      expect(fx.roomAvailable, isFalse);
      await fx.setRoom(2);
      expect(fx.roomWorks, isFalse);
      await store.write('sound_effects', '{"reverb": 99}');
      final other = make();
      await other.init();
      expect(other.room, 0);
    });

    test('damaged kept values are read as off', () async {
      await store.write('sound_effects', '{"bass": "loud", "width": 400}');
      final fx = make();
      await fx.init();
      expect((fx.bass, fx.width), (0, 100));
      await store.write('sound_effects', 'not json');
      final other = make();
      await other.init();
      expect((other.bass, other.width), (0, 0));
    });
  });

  group('the card', () {
    Future<void> show(WidgetTester tester, SoundEffectsController fx) async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: SoundEffectsCard(controller: fx)))));
      await tester.pump();
    }

    testWidgets('two sliders, off at first; sliding sets and keeps the strength; the button turns both off', (tester) async {
      final fx = make();
      await fx.init();
      await show(tester, fx);
      expect(tester.widget<Text>(find.byKey(const Key('fx-bass-note'))).data, 'Off');
      expect(find.byKey(const Key('fx-reset')), findsNothing);
      await tester.drag(find.byKey(const Key('fx-bass')), const Offset(400, 0));
      await tester.pumpAndSettle();
      expect(fx.bass, 100);
      expect(tester.widget<Text>(find.byKey(const Key('fx-bass-note'))).data, '100%');
      expect(await store.read('sound_effects'), contains('"bass":100'));
      await tester.tap(find.byKey(const Key('fx-reset')));
      await tester.pumpAndSettle();
      expect((fx.bass, fx.width), (0, 0));
      expect(find.byKey(const Key('fx-reset')), findsNothing);
    });

    testWidgets('the room sound is chosen from the chips, and turning all off clears it', (tester) async {
      final fx = make();
      await fx.init();
      await show(tester, fx);
      expect(tester.widget<Text>(find.byKey(const Key('fx-room-note'))).data, 'No room');
      await tester.ensureVisible(find.byKey(const Key('fx-room-4')));
      await tester.tap(find.byKey(const Key('fx-room-4')));
      await tester.pumpAndSettle();
      expect(fx.room, 4);
      expect(tester.widget<Text>(find.byKey(const Key('fx-room-note'))).data, 'Medium hall');
      await tester.ensureVisible(find.byKey(const Key('fx-reset')));
      await tester.tap(find.byKey(const Key('fx-reset')));
      await tester.pumpAndSettle();
      expect(fx.room, 0);
    });

    testWidgets('with the usual engine the rooms are greyed out and no room is sent', (tester) async {
      await store.write('sound_effects', '{"bass":0,"width":0,"reverb":4}');
      final fx = SoundEffectsController(backend: backend, store: store, rooms: false);
      await fx.init();
      await fx.reapply();
      expect(backend.effectCalls, isEmpty, reason: 'a room kept from the studio engine is not sent to Android');
      expect(fx.anyOn, isFalse);
      await show(tester, fx);
      expect(tester.widget<Text>(find.byKey(const Key('fx-room-note'))).data, 'Only with the studio engine.');
      expect(tester.widget<ChoiceChip>(find.byKey(const Key('fx-room-4'))).onSelected, isNull);
      expect(tester.widget<ChoiceChip>(find.byKey(const Key('fx-room-4'))).selected, isFalse);
      await fx.setBass(30);
      expect(backend.effectCalls.last.reverb, 0);
      expect(fx.room, 4, reason: 'kept for when the studio engine is on');
    });

    testWidgets('an effect the phone lacks is switched off and says so', (tester) async {
      backend.effectsAvailable = (bass: false, width: true, reverb: true);
      final fx = make();
      await fx.init();
      await show(tester, fx);
      expect(tester.widget<Slider>(find.byKey(const Key('fx-bass'))).onChanged, isNull);
      expect(find.text("This phone doesn't have it."), findsOneWidget);
      expect(tester.widget<Slider>(find.byKey(const Key('fx-width'))).onChanged, isNotNull);
    });
  });
}
