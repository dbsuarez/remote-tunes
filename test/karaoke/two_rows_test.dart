import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:remote_tunes/features/karaoke/lyric_look.dart';
import 'package:remote_tunes/features/karaoke/lyric_stage.dart';
import 'package:remote_tunes/features/karaoke/midi_file.dart';
import 'package:remote_tunes/features/karaoke/stage_backdrop.dart';

void main() {
  effects();
  hold();
  afterBreak();
  nextByHalfway();
  testWidgets('four rows: lines 1-4 in order, and each row\'s line gives way to the one four further on once the next is sung', (tester) async {
    final ms = ValueNotifier<int>(0);
    final lines = [for (var i = 1; i <= 8; i++) StageLine.whole(i * 10000, 'Lyric line 0$i')];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StageTwoLines(lines: lines, position: ms, dim: 0.5, lead: Duration.zero, hold: Duration.zero, look: const LyricLook(rows: 4)))));

    bool shown(String text) => find.textContaining(text, findRichText: true).evaluate().isNotEmpty;
    double y(String t) => tester.getTopLeft(find.textContaining(t, findRichText: true).first).dy;
    Future<void> at(int t) async {
      ms.value = t;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    await at(10500);
    expect([for (var i = 1; i <= 5; i++) shown('line 0$i')], [true, true, true, true, false]);
    expect(y('line 01') < y('line 02') && y('line 02') < y('line 03') && y('line 03') < y('line 04'), isTrue);
    await at(20500); // line 2 sung: line 1 gives way to 5, on the first row
    expect([for (var i = 1; i <= 6; i++) shown('line 0$i')], [false, true, true, true, true, false]);
    expect(y('line 05'), lessThan(y('line 02')));
    await at(30500); // line 3 sung: 2 gives way to 6, on the second row
    expect([for (var i = 2; i <= 7; i++) shown('line 0$i')], [false, true, true, true, true, false]);
    expect(y('line 05'), lessThan(y('line 06')));
    expect(y('line 06'), lessThan(y('line 03')));
    expect(tester.takeException(), isNull);
  });
  testWidgets('the settings: 2 rows or 4, kept', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: LyricLookTiles()))));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('lyric-rows-4')));
    await tester.tap(find.byKey(const Key('lyric-rows-4')));
    await tester.pump();
    expect(LyricLook.current.value.rows, 4);
    expect((await SharedPreferences.getInstance()).getInt('karaoke_lyric_rows'), 4);
    expect((await LyricLook.load()).rows, 4);
    await LyricLook.use(LyricLook.current.value.copyWith(rows: 2));
  });
  test('the number of rows goes to the TV with the rest of the look (2 unless 4)', () {
    expect(LyricLook.fromJson(const LyricLook(rows: 4).toJson()).rows, 4);
    expect(LyricLook.fromJson({'ll': 3}).rows, 2);
    expect(LyricLook.fromJson(const <String, Object?>{}).rows, 2);
  });
  testWidgets('two fixed rows: odd lines on top, even lines below, each replaced once sung', (tester) async {
    final ms = ValueNotifier<int>(0);
    final lines = [for (var i = 1; i <= 5; i++) StageLine.whole(i * 10000, 'Lyric line 0$i')];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StageTwoLines(lines: lines, position: ms, dim: 0.5, lead: Duration.zero, hold: Duration.zero))));

    String? shown(String text) => find.textContaining(text, findRichText: true).evaluate().isEmpty ? null : text;
    Future<void> at(int t) async {
      ms.value = t;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    double y(String t) => tester.getTopLeft(find.textContaining(t, findRichText: true).first).dy;

    await at(10500); // line 1 sung: 1 on top, 2 below
    expect(shown('line 01'), isNotNull);
    expect(shown('line 02'), isNotNull);
    expect(shown('line 03'), isNull);
    expect(y('line 01'), lessThan(y('line 02')));

    await at(20500); // line 2 sung: line 1 stays gone to line 3, on the same top row
    expect(shown('line 01'), isNull);
    expect(shown('line 02'), isNotNull);
    expect(shown('line 03'), isNotNull);
    expect(y('line 03'), lessThan(y('line 02')));

    await at(30500); // line 3 sung: 2 gives way to 4 below
    expect(shown('line 02'), isNull);
    expect(shown('line 03'), isNotNull);
    expect(shown('line 04'), isNotNull);
    expect(y('line 03'), lessThan(y('line 04')));
  });
}

void afterBreak() {
  testWidgets('at once (as up to 1.0.158): after a long break the rows start afresh: the next two lines, the first on top, the sung one gone', (tester) async {
    final ms = ValueNotifier<int>(0);
    StageLine line(int at, String text) => StageLine([for (final (i, w) in text.split(' ').indexed) StageWord(at + i * 400, '$w ')]);
    // Three lines, a break of 20 s, then three more.
    final lines = [line(1000, 'One a b'), line(3000, 'Two c d'), line(5000, 'Three e f'), line(27000, 'Four g h'), line(29000, 'Five i j'), line(31000, 'Six k l')];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StageTwoLines(lines: lines, position: ms, dim: 0.5, lead: Duration.zero, hold: const Duration(milliseconds: 1500), effect: LyricEffect.none, look: const LyricLook(breakWait: false)))));
    bool shown(String t) => find.textContaining(t, findRichText: true).evaluate().isNotEmpty;
    double y(String t) => tester.getTopLeft(find.textContaining(t, findRichText: true).first).dy;
    Future<void> at(int t) async {
      ms.value = t;
      await tester.pump();
      await tester.pump();
    }

    await at(5500); // line 3 (top row) is sung, line 2 still below
    expect(shown('Three'), isTrue);
    await at(12000); // in the break: lines 4 and 5 wait, the sung ones are gone
    expect(shown('Two'), isFalse);
    expect(shown('Three'), isFalse);
    expect(shown('Four'), isTrue);
    expect(shown('Five'), isTrue);
    expect(y('Four'), lessThan(y('Five')), reason: 'the first line after the break is on the top row');
    await at(30600); // line 5 sung (and line 4 read): 4 gives way to 6 on the top row
    expect(shown('Four'), isFalse);
    expect(shown('Six'), isTrue);
    expect(y('Six'), lessThan(y('Five')));
  });

  testWidgets('at once: with a party\'s shorter break (its break card), a line sung after a 6 s break is not shown before it', (tester) async {
    final ms = ValueNotifier<int>(0);
    StageLine line(int at, String text) => StageLine([for (final (i, w) in text.split(' ').indexed) StageWord(at + i * 400, '$w ')]);
    // Two lines, 6 s without words (the last word of Two is at 3800), then two more.
    final lines = [line(1000, 'One a b'), line(3000, 'Two c d'), line(9800, 'Three e f'), line(11800, 'Four g h')];
    Future<void> show(int breakMs) => tester.pumpWidget(MaterialApp(home: Scaffold(body: StageTwoLines(key: ValueKey(breakMs), lines: lines, position: ms, dim: 0.5, lead: Duration.zero, hold: const Duration(milliseconds: 1500), effect: LyricEffect.none, breakMs: breakMs, look: const LyricLook(breakWait: false)))));
    bool shown(String t) => find.textContaining(t, findRichText: true).evaluate().isNotEmpty;
    ms.value = 3600; // Two is being sung (past its middle), just before the break
    await show(lyricBreakMs);
    await tester.pump();
    expect(shown('Three'), isTrue, reason: 'the rows\' own 9 s: 6 s is no break, Three shows after Two as usual');
    await show(5000);
    await tester.pump();
    expect(shown('Two'), isTrue);
    expect(shown('Three'), isFalse, reason: 'after the break: not yet');
    ms.value = 7000; // the break (the card is on the screen): Two has been read
    await tester.pump();
    await tester.pump();
    expect(shown('Three'), isTrue, reason: 'the next page waits through the break');
    expect(shown('Two'), isFalse);
  });

  machine();

  // Real songs from the app's karaoke folder, each with a long break between words in the middle.
  for (final name in ['Pagdating ng Panahon.kar', 'Bruno_Mars_-_Talking_to_the_moon.mid']) {
    testWidgets('a real song ($name): the line after its longest break waits for the break, with the usual break and a party\'s shorter one', (tester) async {
      final file = File('docs/ambiance/for-app/karaoke/$name');
      if (!file.existsSync()) return markTestSkipped('$name is not here');
      final m = MidiFile.parse(file.readAsBytesSync());
      final lines = [
        for (final l in m.lines) StageLine([for (final w in l.words) StageWord((m.secondsAt(w.tick) * 1000).round(), w.text)]),
      ].where((l) => l.words.isNotEmpty).toList();
      // The longest wait between two lines, away from the start and the end.
      var at = 2;
      for (var i = 2; i < lines.length - 2; i++) {
        if (lines[i].words.first.ms - lines[i - 1].words.last.ms > lines[at].words.first.ms - lines[at - 1].words.last.ms) at = i;
      }
      final before = lines[at - 1], after = lines[at];
      final gap = after.words.first.ms - before.words.last.ms;
      expect(gap, greaterThan(9500), reason: 'the song has its break');
      String text(StageLine l) => l.words.map((w) => w.text).join().trim();
      // A few words of the line after the break that are not in the line before it.
      final mark = text(after).split(RegExp(r'\s+')).where((w) => w.length > 2 && !text(before).contains(w)).first;
      final ms = ValueNotifier<int>(0);
      bool shown() => find.textContaining(mark, findRichText: true).evaluate().isNotEmpty;
      for (final breakMs in [lyricBreakMs, 6000]) {
        await tester.pumpWidget(MaterialApp(home: Scaffold(body: StageTwoLines(key: ValueKey(breakMs), lines: lines, position: ms, dim: 0.5, lead: Duration.zero, hold: const Duration(milliseconds: 1500), effect: LyricEffect.none, breakMs: breakMs, look: const LyricLook(breakWait: false)))));
        ms.value = before.words.last.ms - 100; // the last word before the break
        await tester.pump();
        await tester.pump();
        expect(shown(), isFalse, reason: '"$mark" is sung after the break: not shown before it (break $breakMs ms)');
        ms.value = after.words.first.ms - 1500; // near the end of the break
        await tester.pump();
        await tester.pump();
        expect(shown(), isTrue, reason: '"$mark" is there before it is sung (break $breakMs ms)');
      }
    });
  }

  testWidgets('lines timed only as a whole, far apart, are not taken as breaks', (tester) async {
    final ms = ValueNotifier<int>(0);
    final lines = [for (var i = 1; i <= 4; i++) StageLine.whole(i * 12000, 'Lyric line 0$i')];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StageTwoLines(lines: lines, position: ms, dim: 0.5, lead: Duration.zero, hold: Duration.zero, effect: LyricEffect.none))));
    ms.value = 12500;
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('line 01', findRichText: true), findsWidgets);
    expect(find.textContaining('line 02', findRichText: true), findsWidgets, reason: 'the next line waits on the other row as usual');
  });
}

void effects() {
  testWidgets('the effect is kept with the background, and "no effect" changes the line at once', (tester) async {
    const b = StageBackdrop(layout: StageLayout.twoLines);
    expect(b.effect, LyricEffect.fadeRise, reason: 'the current one is the default');
    final back = StageBackdrop.fromJson(b.copyWith(effect: LyricEffect.zoom).toJson());
    expect(back.effect, LyricEffect.zoom);
    expect(StageBackdrop.fromJson(b.toJson()).effect, LyricEffect.fadeRise);
    expect(StageBackdrop.fromJson({'k': 'aurora', 'e': 'nonsense'}).effect, LyricEffect.fadeRise);

    final ms = ValueNotifier<int>(0);
    final lines = [for (var i = 1; i <= 4; i++) StageLine.whole(i * 10000, 'Lyric line 0$i')];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StageTwoLines(lines: lines, position: ms, dim: 0.5, lead: Duration.zero, hold: Duration.zero, effect: LyricEffect.none))));
    ms.value = 20500;
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('line 01', findRichText: true), findsNothing, reason: 'with no effect the old line is gone at once');
    expect(find.textContaining('line 03', findRichText: true), findsWidgets);
  });
}

void hold() {
  testWidgets('a sung line stays a moment after the next one starts, so it can be read to its end', (tester) async {
    final ms = ValueNotifier<int>(0);
    final lines = [for (var i = 1; i <= 4; i++) StageLine.whole(i * 10000, 'Lyric line 0$i')];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StageTwoLines(lines: lines, position: ms, dim: 0.5, lead: Duration.zero, hold: const Duration(milliseconds: 1500), effect: LyricEffect.none))));
    bool shown(String t) => find.textContaining(t, findRichText: true).evaluate().isNotEmpty;
    Future<void> at(int t) async {
      ms.value = t;
      await tester.pump();
      await tester.pump();
    }

    await at(20500); // line 2 has just started: line 1 is still there
    expect(shown('line 01'), isTrue);
    expect(shown('line 03'), isFalse);
    await at(21600); // a moment later it gives way to line 3
    expect(shown('line 01'), isFalse);
    expect(shown('line 03'), isTrue);
  });
}

void nextByHalfway() {
  testWidgets('the line after comes in by the middle of the line being sung, however long a sung line is set to stay', (tester) async {
    final ms = ValueNotifier<int>(0);
    // Line 2 is sung from 10 s to 14 s (word by word); a sung line is set to stay 3 s.
    final lines = [
      StageLine([StageWord(5000, 'One '), StageWord(8000, 'one')]),
      StageLine([StageWord(10000, 'Two '), StageWord(12000, 'two '), StageWord(14000, 'two')]),
      StageLine([StageWord(15000, 'Three '), StageWord(17000, 'three')]),
    ];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StageTwoLines(lines: lines, position: ms, dim: 0.5, effect: LyricEffect.none, hold: const Duration(seconds: 3)))));
    bool shown(String text) => find.textContaining(text, findRichText: true).evaluate().isNotEmpty;
    Future<void> at(int t) async {
      ms.value = t;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    await at(10500);
    expect(shown('One'), isTrue, reason: 'the line just sung can still be read');
    expect(shown('Three'), isFalse);
    await at(12100);
    expect(shown('Three'), isTrue, reason: 'halfway through line 2 (12 s), line 3 is there to read: before, it came at 13 s or later');
    expect(shown('One'), isFalse);
  });
}

/// As a karaoke machine shows them (the default): empty rows in a break, the lines back 4 s before they are sung, with dots.
void machine() {
  StageLine line(int at, String text) => StageLine([for (final (i, w) in text.split(' ').indexed) StageWord(at + i * 400, '$w ')]);
  // Words from 5 s; a break of 20 s after Three; a short one (4 s) after Four.
  final lines = [line(5000, 'One a b'), line(7000, 'Two c d'), line(9000, 'Three e f'), line(30000, 'Four g h'), line(35000, 'Five i j'), line(37000, 'Six k l')];

  Future<bool Function(String)> open(WidgetTester tester, ValueNotifier<int> ms, {({bool start, bool breaks}) dots = (start: true, breaks: true)}) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StageTwoLines(lines: lines, position: ms, dim: 0.5, lead: Duration.zero, hold: const Duration(milliseconds: 1500), effect: LyricEffect.none, dots: dots, look: const LyricLook(rest: 0)))));
    return (t) => find.textContaining(t, findRichText: true).evaluate().isNotEmpty;
  }

  int dots(WidgetTester tester) => tester.widget<CountdownDots>(find.byKey(const Key('stage-dots'))).count;

  testWidgets('machine: the first lines come 4 s before the first word, with dots going out one a second', (tester) async {
    final ms = ValueNotifier<int>(0);
    final shown = await open(tester, ms);
    Future<void> at(int t) async {
      ms.value = t;
      await tester.pump();
      await tester.pump();
    }

    await at(500);
    expect(shown('One'), isFalse, reason: 'the intro: nothing yet');
    await at(1200);
    expect(shown('One') && shown('Two'), isTrue);
    expect(dots(tester), 4);
    await at(3500);
    expect(dots(tester), 2);
    await at(4900);
    expect(dots(tester), 1);
    await at(5000);
    expect(dots(tester), 0, reason: 'gone as the singing starts');
  });

  testWidgets('machine: a break empties the rows once the last line is read; the next lines come back 4 s before, with dots', (tester) async {
    final ms = ValueNotifier<int>(0);
    final shown = await open(tester, ms);
    Future<void> at(int t) async {
      ms.value = t;
      await tester.pump();
      await tester.pump();
    }

    await at(9600);
    expect(shown('Three'), isTrue);
    expect(shown('Four'), isFalse, reason: 'after the break: not before it');
    await at(14000);
    expect(shown('Three') || shown('Four') || shown('Five'), isFalse, reason: 'the break: empty rows');
    expect(dots(tester), 0);
    await at(25900);
    expect(shown('Four'), isFalse);
    await at(26100);
    expect(shown('Four'), isTrue);
    expect(dots(tester), 4);
    await at(29100);
    expect(dots(tester), 1);
    // A 4 s gap (Four's last word at 30800, Five at 35000) is no break: Five already shows under Four.
    await at(30500);
    expect(shown('Five'), isTrue);
  });

  testWidgets('machine: after the last line has been read the rows are empty; the party can turn the dots off', (tester) async {
    final ms = ValueNotifier<int>(0);
    final shown = await open(tester, ms, dots: (start: false, breaks: true));
    Future<void> at(int t) async {
      ms.value = t;
      await tester.pump();
      await tester.pump();
    }

    await at(3000);
    expect(shown('One'), isTrue);
    expect(dots(tester), 0, reason: 'no dots at the start');
    await at(27000);
    expect(dots(tester), 3, reason: 'still after the break');
    await at(37900);
    expect(shown('Six'), isTrue);
    await at(42000);
    expect(shown('Six') || shown('Five'), isFalse, reason: 'the song is over: nothing stays');
  });

  test('machine: the setting goes to the TV, on unless the phone said off', () {
    expect(LyricLook.fromJson(const LyricLook(breakWait: false).toJson()).breakWait, isFalse);
    expect(LyricLook.fromJson(const <String, Object?>{}).breakWait, isTrue);
  });
}
