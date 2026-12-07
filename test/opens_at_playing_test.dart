import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/music/opens_at_playing.dart';

Widget _list(int count, int current) => MaterialApp(
      home: Scaffold(
        body: OpensAtPlaying(
          count: count,
          current: current,
          rowHeight: 64,
          itemBuilder: (_, i) => Text('song $i'),
        ),
      ),
    );

void main() {
  testWidgets('opens with the song playing in view', (tester) async {
    await tester.pumpWidget(_list(200, 120));
    expect(find.text('song 120'), findsOneWidget);
    expect(find.text('song 0'), findsNothing);
  });

  testWidgets('the first and last songs do not scroll past the ends', (tester) async {
    await tester.pumpWidget(_list(200, 199));
    expect(find.text('song 199'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_list(200, 0));
    expect(tester.getTopLeft(find.text('song 0')).dy, 0);
  });

  testWidgets('a short list, or nothing playing, starts at the top', (tester) async {
    await tester.pumpWidget(_list(3, 2));
    expect(tester.getTopLeft(find.text('song 0')).dy, 0);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_list(200, -1));
    expect(tester.getTopLeft(find.text('song 0')).dy, 0);
  });
}
