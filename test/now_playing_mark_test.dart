import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/music/music_source.dart';
import 'package:remote_tunes/features/music/song_art.dart';

class _NoArt implements MusicSource {
  @override
  Future<Uint8List?> artFor(int songId, {int size = 96}) async => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  tearDown(() => SongArt.playing.value = null);

  testWidgets('every list marks the song that plays now on its picture; a mark of the list itself (selected) wins', (tester) async {
    final source = _NoArt();
    await tester.pumpWidget(MaterialApp(
      home: Column(children: [
        SongArt(key: const Key('a'), source: source, songId: 1),
        SongArt(key: const Key('b'), source: source, songId: 2),
        SongArt(key: const Key('c'), source: source, songId: 2, overlayIcon: Icons.check_rounded),
      ]),
    ));
    await tester.pump();
    Finder mark(String k) => find.descendant(of: find.byKey(Key(k)), matching: find.byIcon(Icons.graphic_eq_rounded));
    expect(mark('a'), findsNothing);
    SongArt.playing.value = 2;
    await tester.pump();
    expect(mark('a'), findsNothing);
    expect(mark('b'), findsOneWidget);
    expect(mark('c'), findsNothing, reason: 'the list\'s own mark (chosen) shows instead');
    SongArt.playing.value = 1;
    await tester.pump();
    expect(mark('a'), findsOneWidget);
    expect(mark('b'), findsNothing);
    SongArt.playing.value = null;
    await tester.pump();
    expect(find.byIcon(Icons.graphic_eq_rounded), findsNothing);
  });
}
