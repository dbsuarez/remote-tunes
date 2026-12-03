import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/player/audio/soloud_backend.dart';
import 'package:remote_tunes/features/player/eq/equalizer_controller.dart';
import 'package:remote_tunes/features/player/eq/equalizer_screen.dart';

import 'helpers/fake_audio_backend.dart';
import 'helpers/memory_eq_store.dart';

void main() {
  group('the room sounds of the studio engine', () {
    test('none is no reverb, and each of the six has its own size, from small to large', () {
      expect(studioRoom(0), isNull);
      expect(studioRoom(7), isNull);
      final sizes = [for (final i in [1, 2, 3, 4, 5]) studioRoom(i)!.size];
      expect(sizes, [...sizes]..sort(), reason: 'rooms get bigger up to the large hall');
      expect(studioRoom(6)!.damp, lessThan(studioRoom(1)!.damp), reason: 'a plate is bright');
      for (var i = 1; i <= 6; i++) {
        final r = studioRoom(i)!;
        expect(r.size, inInclusiveRange(0, 1));
        expect(r.damp, inInclusiveRange(0, 1));
        expect(r.wet, inInclusiveRange(0.05, 0.5), reason: 'a room, not a cave of echo');
      }
    });

    test('bass boost grows with the strength and is clamped', () {
      expect(studioBass(0).wet, 0);
      expect(studioBass(1000).wet, 1);
      expect(studioBass(500).boost, greaterThan(studioBass(100).boost));
      expect(studioBass(99999).boost, studioBass(1000).boost);
      expect(studioBass(-5).wet, 0);
      expect(studioBass(1000).boost, lessThanOrEqualTo(4), reason: 'a full boost is not a factor of six any more');
    });

    test('the stronger the bass, the more the whole sound is turned down, and a limiter helps', () {
      expect(studioBassHeadroomDb(0), 0);
      expect(studioBassHeadroomDb(500), closeTo(2.25, 0.001));
      expect(studioBassHeadroomDb(1000), 4.5);
      expect(studioBassHeadroomDb(9999), 4.5);
      expect(studioNeedsLimiter(0, const [0, 1, 2, 0, 0, 0, 0, 0]), isFalse);
      expect(studioNeedsLimiter(100, const [0, 0, 0, 0, 0, 0, 0, 0]), isTrue);
      expect(studioNeedsLimiter(0, const [0, 0, 4, 0, 0, 0, 0, 0]), isTrue, reason: 'a big boost in the equalizer');
    });
  });

  group('the equalizer of the studio engine', () {
    test('a flat curve, or none, is flat at all eight points', () {
      expect(studioEqCurve([null, null]), everyElement(0));
      expect(studioEqCurve([(hz: const [60.0, 230.0, 910.0, 3600.0, 14000.0], db: const [0.0, 0.0, 0.0, 0.0, 0.0]), null]), everyElement(0));
      expect(studioEqCurve([]).length, studioEqPoints.length);
    });

    test('a bass boost lifts the lowest points and leaves the high ones', () {
      final curve = studioEqCurve([(hz: const [60.0, 230.0, 910.0, 3600.0, 14000.0], db: const [8.0, 4.0, 0.0, 0.0, 0.0]), null]);
      expect(curve.first, 8);
      expect(curve[1], greaterThan(0));
      expect(curve[1], lessThan(8));
      expect(curve.last, 0);
    });

    test('two curves add up in dB', () {
      final one = (hz: const [100.0, 10000.0], db: const [3.0, 3.0]);
      final two = (hz: const [100.0, 10000.0], db: const [2.0, 2.0]);
      expect(studioEqCurve([one, two]), everyElement(closeTo(5, 0.0001)));
    });

    test('dB become a volume from 0 to 4', () {
      expect(studioEqVolume(0), 1);
      expect(studioEqVolume(6), closeTo(1.995, 0.01));
      expect(studioEqVolume(-60), lessThan(0.01));
      expect(studioEqVolume(40), 4);
    });
  });

  studioEqualizerSwitchTests();
}

class _Studio implements StudioEqualizerOption {
  _Studio(this.on);
  bool on;
  @override
  bool get studioEqualizer => on;
  @override
  Future<void> setStudioEqualizer(bool value) async => on = value;
}

void studioEqualizerSwitchTests() {
  group('the equalizer switch of the studio engine', () {
    Future<void> open(WidgetTester tester, StudioEqualizerOption? studio) async {
      tester.view.physicalSize = const Size(420, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final backend = FakeAudioBackend();
      final c = EqualizerController(backend: backend, store: MemoryEqStore(), outputRoute: () async => 'speaker');
      await tester.runAsync(() => c.init());
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: EqualizerView(controller: c, studio: studio))));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 50));
    }

    testWidgets('is only on the page when the studio engine plays, and switches it', (tester) async {
      await open(tester, null);
      expect(find.byKey(const Key('studio-equalizer')), findsNothing);
      final studio = _Studio(true);
      await open(tester, studio);
      await tester.ensureVisible(find.byKey(const Key('studio-equalizer')));
      expect(tester.widget<SwitchListTile>(find.byKey(const Key('studio-equalizer'))).value, isTrue);
      await tester.tap(find.byKey(const Key('studio-equalizer')));
      await tester.pumpAndSettle();
      expect(studio.on, isFalse);
      expect(tester.widget<SwitchListTile>(find.byKey(const Key('studio-equalizer'))).value, isFalse);
    });
  });
}
