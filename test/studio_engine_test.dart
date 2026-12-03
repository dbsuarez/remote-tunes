import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/player/audio/soloud_backend.dart';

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
    });
  });

  testWidgets('placeholder to keep the widget binding available', (tester) async {
    await tester.pumpWidget(const SizedBox());
  });
}
