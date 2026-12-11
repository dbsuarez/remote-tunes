import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/lyric_look.dart';
import 'package:remote_tunes/features/karaoke/lyric_stage.dart';
import 'package:remote_tunes/features/karaoke/sung_text.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  tearDown(() => LyricLook.current.value = const LyricLook());

  test('a piece is sung until the next one, not through a long pause, and a line timed only as a whole is lit at once', () {
    final p = sungPieces([(ms: 1000, text: 'of '), (ms: 1400, text: 'change, '), (ms: 9000, text: 'you')], 20000);
    expect([for (final x in p) (x.fromMs, x.toMs)], [(1000, 1400), (1400, 2900), (9000, 9270)]);
    expect(sungPieces([(ms: 1000, text: 'you')], 1100).single.toMs, 1100, reason: 'the next line has begun');
    expect(sungPieces([(ms: 1000, text: 'The whole line')], 5000).single.toMs, 1000);
  });

  test('the colour goes through the letters in proportion, and on to the second row', () {
    final boxes = [
      (piece: (text: 'ab', fromMs: 0.0, toMs: 1000.0), parts: [(rect: const Rect.fromLTRB(10, 0, 50, 20), row: 0)]),
      (piece: (text: 'cd', fromMs: 1000.0, toMs: 2000.0), parts: [(rect: const Rect.fromLTRB(5, 20, 105, 40), row: 1)]),
    ];
    expect(sungEdges(boxes, 2, -1), [double.negativeInfinity, double.negativeInfinity]);
    expect(sungEdges(boxes, 2, 250), [20, double.negativeInfinity]);
    expect(sungEdges(boxes, 2, 1500), [double.infinity, 55]);
    expect(sungEdges(boxes, 2, 2000), [double.infinity, double.infinity]);
  });

  testWidgets('the clock moves on every frame between reports, never back, rests in a pause and follows a jump', (tester) async {
    final ms = ValueNotifier(0);
    final clock = LyricClock(tester, ms);
    final seen = <double>[];
    clock.addListener(() => seen.add(clock.value));
    await tester.pump();
    for (var t = 100; t <= 2000; t += 100) {
      ms.value = t + (t % 300 == 0 ? 30 : -30); // reports that are a little early or late
      for (var f = 0; f < 6; f++) {
        await tester.pump(const Duration(microseconds: 16667));
      }
    }
    expect(seen.length, greaterThan(100), reason: 'about one for each frame');
    for (var i = 1; i < seen.length; i++) {
      expect(seen[i] - seen[i - 1], inInclusiveRange(0, 40), reason: 'no steps');
    }
    expect(clock.value, closeTo(2070, 80));
    await tester.pumpAndSettle();
    expect(clock.value, lessThan(2400), reason: 'a pause: it rests');
    ms.value = 500;
    expect(clock.value, 500);
    clock.dispose();
  });

  testWidgets('both looks show the words; the machine look has no band; the choice is kept', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final ms = ValueNotifier(0);
    final lines = [for (var i = 1; i <= 4; i++) StageLine([StageWord(i * 2000, 'Lyric '), StageWord(i * 2000 + 500, 'line 0$i')])];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StageTwoLines(lines: lines, position: ms, dim: 0.5))));
    for (final style in LyricStyle.values) {
      for (final flow in [true, false]) {
        await LyricLook.choose(style: style, flow: flow);
        ms.value = 2600;
        await tester.pumpAndSettle();
        expect(find.textContaining('line 01', findRichText: true), findsWidgets);
        expect(find.byType(SungText).evaluate().isNotEmpty, style == LyricStyle.machine || flow);
        expect(find.ancestor(of: find.textContaining('line 01', findRichText: true).first, matching: find.byWidgetPredicate((w) => w is Container && w.decoration is BoxDecoration)).evaluate().isEmpty, style == LyricStyle.machine);
        LyricLook.current.value = const LyricLook();
        expect(await LyricLook.load(), LyricLook(style: style, flow: flow));
      }
    }
  });

  testWidgets('the settings change the look', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: LyricLookTiles()))));
    await tester.tap(find.byKey(const Key('lyric-style-original')));
    await tester.tap(find.byKey(const Key('lyric-flow')));
    await tester.pumpAndSettle();
    expect(LyricLook.current.value, const LyricLook(style: LyricStyle.original, flow: false));
  });

  testWidgets('colour, size, outline, shadow and place show in the rows, are kept, and go to the TV', (tester) async {
    SharedPreferences.setMockInitialValues({});
    const look = LyricLook(colour: 0xFFFDD835, size: 1.5, outline: 0, shadow: true, place: LyricPlace.split);
    await tester.runAsync(() => LyricLook.use(look));
    LyricLook.current.value = const LyricLook();
    expect(await tester.runAsync(LyricLook.load), look);
    expect(LyricLook.fromJson(look.toJson()), look);
    expect(LyricLook.fromJson(look.copyWith(rest: 20).toJson()).rest, 20);
    expect(LyricLook.fromJson({'lz': 99, 'lo': -4, 'lp': 'nowhere', 'lc': 'red'}), const LyricLook(size: LyricLook.largest, outline: 0));
    final position = ValueNotifier(0);
    addTearDown(position.dispose);
    Future<(SungText, SungText, double)> rows(LyricLook l) async {
      LyricLook.current.value = l;
      await tester.pumpWidget(MaterialApp(home: Align(alignment: Alignment.bottomCenter, child: StageTwoLines(lines: const [StageLine([StageWord(0, 'one')]), StageLine([StageWord(900, 'two')])], position: position, dim: 0.5))));
      await tester.pump(const Duration(seconds: 1));
      final f = find.byType(SungText);
      return (tester.widget<SungText>(f.first), tester.widget<SungText>(f.last), tester.getCenter(f.last).dy - tester.getCenter(f.first).dy);
    }

    final usual = await rows(const LyricLook());
    expect(usual.$1.sung.fill, const Color(machinePink));
    final mine = await rows(look);
    expect(tester.takeException(), isNull);
    expect(mine.$1.sung, (fill: const Color(0xFFFDD835), edge: Colors.black), reason: 'a light colour keeps the dark edge');
    expect(mine.$1.style.fontSize!, closeTo(usual.$1.style.fontSize! * 1.5, 0.1));
    expect(mine.$1.edgeWidth, 0);
    expect(mine.$1.shadow, isTrue);
    expect(mine.$3, greaterThan(usual.$3 * 3), reason: 'one at the top, one at the bottom');
    await rows(const LyricLook(place: LyricPlace.sides));
    expect(tester.getCenter(find.byType(SungText).first).dx, lessThan(200));
    expect(tester.getCenter(find.byType(SungText).last).dx, greaterThan(600));
    await rows(const LyricLook(style: LyricStyle.original, place: LyricPlace.split));
    expect(tester.takeException(), isNull);
  });

  test('with a colour for every song, each song gets another one', () async {
    SharedPreferences.setMockInitialValues({});
    await LyricLook.use(const LyricLook(colour: 0xFFFF0000));
    await LyricLook.nextSong();
    expect(LyricLook.current.value.shownColour, 0xFFFF0000);
    await LyricLook.use(const LyricLook(randomColour: true));
    for (var i = 0; i < 20; i++) {
      final before = LyricLook.current.value.shownColour;
      await LyricLook.nextSong();
      expect(LyricLook.current.value.shownColour, allOf(isNot(before), isNot(0)));
    }
    expect((LyricLook.current.value.toJson())['lc'], LyricLook.current.value.songColour);
  });
}
