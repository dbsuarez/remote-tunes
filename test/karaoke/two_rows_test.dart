import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/lyric_stage.dart';
import 'package:remote_tunes/features/karaoke/stage_backdrop.dart';

void main() {
  effects();
  testWidgets('two fixed rows: odd lines on top, even lines below, each replaced once sung', (tester) async {
    final ms = ValueNotifier<int>(0);
    final lines = [for (var i = 1; i <= 5; i++) StageLine.whole(i * 10000, 'Lyric line 0$i')];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StageTwoLines(lines: lines, position: ms, dim: 0.5, lead: Duration.zero))));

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
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StageTwoLines(lines: lines, position: ms, dim: 0.5, lead: Duration.zero, effect: LyricEffect.none))));
    ms.value = 20500;
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('line 01', findRichText: true), findsNothing, reason: 'with no effect the old line is gone at once');
    expect(find.textContaining('line 03', findRichText: true), findsWidgets);
  });
}
