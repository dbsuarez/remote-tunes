import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/party_rules.dart';
import 'package:remote_tunes/features/karaoke/score_card.dart';

void main() {
  Future<void> card(WidgetTester tester, int score, {int confetti = 70, int ms = 3600, bool always = false}) => tester.pumpWidget(MaterialApp(
        home: PartyScoreCard(
          result: SongResult(singer: 'Ana', title: 'Boom', score: score, votes: 1),
          onTap: () {},
          confetti: confetti,
          confettiFor: Duration(milliseconds: ms),
          confettiAlways: always,
        ),
      ));
  final rain = find.byKey(const Key('party-confetti'));

  testWidgets('under the score: the singer, and the guests\' votes when they voted (no "auto score")', (tester) async {
    await tester.pumpWidget(MaterialApp(home: PartyScoreCard(result: const SongResult(singer: 'Ana', title: 'Boom', score: 88, votes: 0), onTap: () {})));
    expect(find.text('Ana'), findsOneWidget);
    expect(find.textContaining('auto score'), findsNothing);
    await tester.pumpWidget(MaterialApp(home: PartyScoreCard(result: const SongResult(singer: 'Ana', title: 'Boom', score: 88, votes: 2), onTap: () {})));
    expect(find.text('Ana • 2 guest votes'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a long rain keeps falling as long as it is set to', (tester) async {
    await card(tester, 90, ms: 10000);
    await tester.pump(const Duration(milliseconds: 2400 + 8000));
    expect(rain, findsOneWidget, reason: '8 s in, of 10');
    await tester.pump(const Duration(milliseconds: 2100));
    expect(rain, findsNothing);
  });

  testWidgets('none at all when it is off', (tester) async {
    await card(tester, 95, confetti: 0);
    await tester.pump(const Duration(milliseconds: 3000));
    expect(rain, findsNothing);
  });

  testWidgets('a low score: none, unless it is for every score', (tester) async {
    await card(tester, 40);
    await tester.pump(const Duration(milliseconds: 3000));
    expect(rain, findsNothing);
    await tester.pumpWidget(const SizedBox());
    await card(tester, 40, always: true, confetti: 300);
    await tester.pump(const Duration(milliseconds: 3000));
    expect(rain, findsOneWidget);
  });

  testWidgets('a box that stops drawing for 3 s as the score comes: with a longest step the count waits for it', (tester) async {
    Duration? pause;
    Future<void> show({Duration? step}) => tester.pumpWidget(MaterialApp(
          home: PartyScoreCard(
            key: UniqueKey(),
            result: const SongResult(singer: 'Ana', title: 'Boom', score: 90, votes: 0),
            onTap: () {},
            countFor: const Duration(milliseconds: 4000),
            longestStep: step,
            onDone: (p) => pause = p,
          ),
        ));
    String shown() => tester.widget<Text>(find.byKey(const Key('party-score'))).data!;
    // As the clock goes (a phone): the 3 s are gone from the count.
    await show();
    await tester.pump(const Duration(seconds: 3));
    final byClock = int.parse(shown());
    // The TV: it goes on where it was.
    await show(step: const Duration(milliseconds: 200));
    await tester.pump(const Duration(seconds: 3));
    expect(int.parse(shown()), lessThan(byClock));
    expect(int.parse(shown()), lessThan(30), reason: 'one step of 0.2 s of the 4 s count');
    for (var i = 0; i < 120; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(shown(), '90');
    expect(pause, const Duration(seconds: 3), reason: 'the longest pause is told (the TV logs it)');
  });

  testWidgets('rolling digits (as on a karaoke machine): both spin, the first stops, then the last at the end', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: PartyScoreCard(
        result: const SongResult(singer: 'Ana', title: 'Boom', score: 97, votes: 0),
        onTap: () {},
        countFor: const Duration(milliseconds: 4000),
        style: ScoreStyle.rolling,
      ),
    ));
    String shown() => tester.widget<Text>(find.byKey(const Key('party-score'))).data!;
    final seen = <String>{};
    // The first 3 s: neither has stopped; they change all the time.
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      expect(shown(), hasLength(2));
      seen.add(shown());
    }
    expect(seen.length, greaterThan(10), reason: 'spinning');
    // Past 78%: the 9 stands, the last still spins.
    await tester.pump(const Duration(milliseconds: 300));
    final late = <String>{};
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      expect(shown()[0], '9');
      late.add(shown()[1]);
    }
    expect(late.length, greaterThan(1));
    await tester.pump(const Duration(milliseconds: 500));
    expect(shown(), '97');
    expect(find.text('PERFECT'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });
}
