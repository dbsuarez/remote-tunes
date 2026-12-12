import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/party_history.dart';
import 'package:remote_tunes/features/karaoke/party_recap.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final t0 = DateTime(2026, 12, 12, 20);
  SungSong sung(int min, String singer, String title, int? score) =>
      SungSong(at: t0.add(Duration(minutes: min)), path: '/k/$title.kar', title: title, artist: 'X', singer: singer, score: score);

  test('the night: songs, singers, time, the star, the best song, who sang the most and the song sung most', () {
    final tonight = [
      sung(5, 'Ana', 'Dancing Queen', 88),
      sung(10, 'Ben', 'My Way', 95),
      sung(15, 'Ana', 'Dancing Queen', 90),
      sung(20, 'ana', 'Hero', null),
    ];
    final ranks = [(name: 'Ana', sung: 3, best: 90, average: 89), (name: 'Ben', sung: 1, best: 95, average: 95)];
    final r = PartyRecap.of(tonight, ranks, from: t0, to: t0.add(const Duration(minutes: 130)));
    expect(r.songs, 4);
    expect(r.singers, 2, reason: 'Ana and ana are the same singer');
    expect(r.line, '4 songs • 2 singers • 2 h 10 min');
    expect(r.star, (name: 'Ana', average: 89));
    expect(r.best, (singer: 'Ben', title: 'My Way', score: 95));
    expect(r.most, (name: 'Ana', songs: 3));
    expect(r.favourite, (title: 'Dancing Queen', times: 2));
    final back = PartyRecap.fromJson(r.toJson())!;
    expect(back.toJson(), r.toJson());
  });

  test('with no scores and nobody standing out there are no awards', () {
    final r = PartyRecap.of([sung(1, 'Ana', 'A', null), sung(2, 'Ben', 'B', null)], const [], from: t0, to: t0);
    expect((r.star, r.best, r.most, r.favourite), (null, null, null, null));
    expect(r.line, '2 songs • 2 singers');
    expect(PartyRecap.of([sung(1, 'Ana', 'A', null)], const [], from: t0, to: t0.add(const Duration(minutes: 45))).line, '1 song • 1 singer • 45 min');
  });

  test('the last recap is kept', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await PartyRecap.last(), isNull);
    await PartyRecap.of([sung(1, 'Ana', 'A', 80)], const [(name: 'Ana', sung: 1, best: 80, average: 80)], from: t0, to: t0).save();
    expect((await PartyRecap.last())?.star?.name, 'Ana');
  });

  testWidgets('the recap fits a phone and shows the awards and the ranks', (tester) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final r = PartyRecap.of(
      [for (var i = 0; i < 8; i++) sung(i, 'Singer with a rather long name $i', 'A song with a very long title indeed $i', 70 + i), sung(9, 'Singer with a rather long name 1', 'X', 99)],
      [for (var i = 7; i >= 0; i--) (name: 'Singer with a rather long name $i', sung: 1, best: 70 + i, average: 70 + i)],
      from: t0,
      to: t0.add(const Duration(minutes: 30)),
    );
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (c) => TextButton(onPressed: () => showPartyRecap(c, r), child: const Text('go')))));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    for (final k in ['recap-star', 'recap-best', 'recap-most']) {
      expect(find.byKey(Key(k)), findsOneWidget);
    }
    expect(find.byKey(const Key('recap-favourite')), findsNothing);
    expect(find.byKey(const ValueKey('recap-rank-Singer with a rather long name 7')), findsOneWidget);
    expect(find.byKey(const ValueKey('recap-rank-Singer with a rather long name 2')), findsNothing, reason: 'the top five');
  });
}
