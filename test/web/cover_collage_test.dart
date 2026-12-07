import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/core/protocol/library_models.dart';
import 'package:remote_tunes/core/session/playback_session.dart';
import 'package:remote_tunes/web/studio/studio_shell.dart';

class _Session implements PlaybackSession {
  final asked = <int>[];
  final radii = <double?>[];

  @override
  Widget art(int? songId, {required double size, double? radius}) {
    asked.add(songId ?? 0);
    radii.add(radius);
    return Container(key: ValueKey('art-$songId'), color: Colors.primaries[(songId ?? 0) % Colors.primaries.length]);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

RemoteSong song(int id, String album, [String artist = 'A']) => RemoteSong.fromJson({'id': id, 'title': 'T$id', 'artist': artist, 'album': album});

void main() {
  test('the covers to use are the first songs of different albums, four at most', () {
    final songs = [song(1, 'X'), song(2, 'X'), song(3, 'Y'), song(4, 'Z'), song(5, 'Y'), song(6, 'W'), song(7, 'V')];
    expect(CoverCollage.distinct(songs).map((s) => s.id), [1, 3, 4, 6]);
    expect(CoverCollage.distinct([song(1, 'X'), song(2, 'x')]).map((s) => s.id), [1], reason: 'the same album, whatever its case');
    expect(CoverCollage.distinct([song(1, 'X', 'A'), song(2, 'X', 'B')]).length, 2, reason: 'another artist, another cover');
  });

  Future<_Session> show(WidgetTester tester, List<RemoteSong> songs) async {
    final session = _Session();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: CoverCollage(songs: songs, session: session, size: 140)))));
    return session;
  }

  testWidgets('four albums: four covers in a square', (tester) async {
    final session = await show(tester, [song(1, 'A'), song(2, 'B'), song(3, 'C'), song(4, 'D'), song(5, 'E')]);
    expect(session.radii, [0, 0, 0, 0], reason: 'square covers: only the whole picture is rounded');
    expect(find.byKey(const Key('studio-cover-collage')), findsOneWidget);
    for (final id in [1, 2, 3, 4]) {
      expect(find.byKey(ValueKey('art-$id')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('art-5')), findsNothing);
    final r = tester.getRect(find.byKey(const Key('studio-cover-collage')));
    expect(r.width, r.height);
  });

  testWidgets('two albums fill the square (a b / b a); one album is just its cover', (tester) async {
    await show(tester, [song(1, 'A'), song(2, 'B')]);
    expect(find.byKey(const ValueKey('art-1')), findsNWidgets(2));
    expect(find.byKey(const ValueKey('art-2')), findsNWidgets(2));
    await show(tester, [song(1, 'A'), song(2, 'A')]);
    await tester.pump();
    expect(find.byKey(const Key('studio-cover-collage')), findsNothing);
    expect(find.byKey(const ValueKey('art-1')), findsOneWidget);
  });
}
