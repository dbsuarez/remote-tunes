import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/music/cover_colour.dart';

Uint8List _pixels(List<(Color, int)> parts) => Uint8List.fromList([
      for (final (c, n) in parts)
        for (var i = 0; i < n; i++) ...[(c.r * 255).round(), (c.g * 255).round(), (c.b * 255).round(), 255],
    ]);

void main() {
  test('a cover that is mostly blue with a bit of red gives a dark blue, light enough for white letters', () {
    final c = colourOfPixels(_pixels([(const Color(0xFF1E88E5), 70), (const Color(0xFFE53935), 20), (Colors.white, 10)]))!;
    final hsl = HSLColor.fromColor(c);
    expect(hsl.hue, closeTo(HSLColor.fromColor(const Color(0xFF1E88E5)).hue, 15));
    expect(hsl.lightness, inInclusiveRange(0.21, 0.39));
  });

  test('a grey cover keeps its grey; nothing to read gives nothing', () {
    final c = colourOfPixels(_pixels([(const Color(0xFF808080), 100)]))!;
    expect(HSLColor.fromColor(c).saturation, lessThan(0.05));
    expect(colourOfPixels(Uint8List(0)), isNull);
  });

  testWidgets('the tint behind Now Playing follows the cover', (t) async {
    await t.pumpWidget(MaterialApp(home: CoverTint(path: '/art/1.jpg', fileImage: (_) => const AssetImage('x'), read: (key, _) async => key == '/art/1.jpg' ? Colors.red : Colors.green)));
    await t.pumpAndSettle();
    Color top() => ((t.widget<AnimatedContainer>(find.byKey(const Key('cover-tint'))).decoration as BoxDecoration).gradient as LinearGradient).colors.first;
    expect(top().r, greaterThan(0.5));
    await t.pumpWidget(MaterialApp(home: CoverTint(path: '/art/2.jpg', fileImage: (_) => const AssetImage('x'), read: (key, _) async => key == '/art/1.jpg' ? Colors.red : Colors.green)));
    await t.pumpAndSettle();
    expect(top().g, greaterThan(0.3));
    await t.pumpWidget(MaterialApp(home: CoverTint(read: (key, _) async => Colors.red)));
    await t.pumpAndSettle();
    expect(top().a, 0);
  });
}
