import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/core/screen_awake.dart';
import 'package:remote_tunes/features/music/lyrics_stage_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:remote_tunes/features/karaoke/lyric_stage.dart' show StageWords;
import 'package:remote_tunes/core/protocol/library_models.dart';
import 'package:remote_tunes/features/music/lyrics_view.dart';

const _lrc = '''
[00:05.00]Intro
[00:12.50]First line
[00:20.00]Second line
[01:30]Last
''';

const synced = RemoteLyrics(found: true, synced: _lrc, source: 'LRCLIB');

Widget host(
  Future<RemoteLyrics> Function(int) fetch, {
  int position = 0,
  ValueChanged<int>? onSeek,
  String title = 'Killing in the Name',
  String artist = 'Rage',
  bool stage = false,
  bool stagePortrait = false,
  List<String>? buttons,
  bool queue = false,
}) =>
    MaterialApp(
      theme: ThemeData.dark(useMaterial3: true),
      home: Scaffold(
        body: Center(
          child: CoverWithLyrics(
            cover: Container(key: const Key('cover'), color: Colors.purple),
            size: 320,
            radius: 20,
            songId: 5,
            title: title,
            artist: artist,
            positionSeconds: position,
            isPlaying: false,
            fetch: fetch,
            onSeek: onSeek,
            stageFullscreen: stage,
            stagePortrait: stagePortrait,
            onToggle: buttons == null ? null : () => buttons.add('toggle'),
            onPrevious: buttons == null ? null : () => buttons.add('previous'),
            onNext: buttons == null ? null : () => buttons.add('next'),
            queuePanel: queue ? (ctx, close) => ListTile(key: const Key('a-queue-song'), title: const Text('Next one'), onTap: close) : null,
          ),
        ),
      ),
    );

Future<void> show(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Show lyrics'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
}

FadeTransition coverFade(WidgetTester tester) => tester.widget<FadeTransition>(find
    .ancestor(of: find.byKey(const Key('cover')), matching: find.byType(FadeTransition))
    .first);

TextStyle styleOf(WidgetTester tester, String text, {Type? inside}) {
  var f = find.ancestor(of: find.text(text), matching: find.byType(AnimatedDefaultTextStyle));
  if (inside != null) f = find.descendant(of: find.byType(inside), matching: f);
  // A line's own style (line height 1.25); the others belong to Material.
  return tester
      .widgetList<AnimatedDefaultTextStyle>(f)
      .firstWhere((w) => w.style.height == 1.25)
      .style;
}

void main() {
  testWidgets('the cover fades out completely and the lyrics take its place', (tester) async {
    await tester.pumpWidget(host((id) async => synced));
    expect(coverFade(tester).opacity.value, 1.0);
    await tester.tap(find.byTooltip('Show lyrics'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(coverFade(tester).opacity.value, lessThan(1.0), reason: 'fading');
    await tester.pump(const Duration(milliseconds: 600));
    expect(coverFade(tester).opacity.value, 0.0, reason: 'gone: nothing of it shows through');
    expect(find.byType(LyricsCard), findsOneWidget);
  });

  testWidgets('the cover and the lyrics are never both fully visible', (tester) async {
    await tester.pumpWidget(host((id) async => synced));
    await tester.tap(find.byTooltip('Show lyrics'));
    await tester.pump();
    for (var ms = 0; ms < 460; ms += 40) {
      await tester.pump(const Duration(milliseconds: 40));
      final cover = coverFade(tester).opacity.value;
      final lyrics = tester
          .widget<FadeTransition>(find
              .ancestor(of: find.byType(LyricsCard), matching: find.byType(FadeTransition))
              .first)
          .opacity
          .value;
      expect(cover + lyrics, lessThanOrEqualTo(1.001), reason: 'at $ms ms');
    }
  });

  testWidgets('the button brings the cover back, and taps no longer reach the lyrics',
      (tester) async {
    await tester.pumpWidget(host((id) async => synced));
    await show(tester);
    await tester.tap(find.byTooltip('Show cover'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(coverFade(tester).opacity.value, 1.0);
    expect(find.byTooltip('Show lyrics'), findsOneWidget);
    final ignoring = tester
        .widgetList<IgnorePointer>(find.ancestor(
            of: find.byType(LyricsCard, skipOffstage: false),
            matching: find.byType(IgnorePointer)))
        .any((w) => w.ignoring);
    expect(ignoring, isTrue);
  });

  testWidgets('the card fills the cover space, with a margin', (tester) async {
    await tester.pumpWidget(host((id) async => synced));
    await show(tester);
    final size = tester.getSize(
        find.descendant(of: find.byType(LyricsCard), matching: find.byType(DecoratedBox)).first);
    expect(size.width, closeTo(320 - 12, 1));
    expect(size.height, closeTo(320 - 12, 1));
  });

  testWidgets('the line being sung is the biggest and brightest', (tester) async {
    await tester.pumpWidget(host((id) async => synced, position: 13));
    await show(tester);
    await tester.pump(const Duration(milliseconds: 600));
    final now = styleOf(tester, 'First line');
    final next = styleOf(tester, 'Second line');
    final far = styleOf(tester, 'Last');
    expect(now.fontWeight, FontWeight.w800);
    expect(now.color, Colors.white);
    expect(next.fontSize!, lessThan(now.fontSize!));
    expect(far.fontSize!, lessThanOrEqualTo(next.fontSize!));
    expect(far.color!.a, lessThan(next.color!.a));
  });

  testWidgets('the credit is a quiet line at the foot', (tester) async {
    await tester.pumpWidget(host((id) async => synced));
    await show(tester);
    expect(find.text('Lyrics: LRCLIB'), findsOneWidget);
  });

  testWidgets('plain lyrics get the same card and credit', (tester) async {
    await tester.pumpWidget(host(
        (id) async => const RemoteLyrics(found: true, plain: 'La la la', source: 'lyrics.ovh')));
    await show(tester);
    expect(find.byType(LyricsCard), findsOneWidget);
    expect(find.text('La la la'), findsOneWidget);
    expect(find.text('Lyrics: lyrics.ovh'), findsOneWidget);
  });

  testWidgets('"Show fullscreen" is on the lyrics card', (tester) async {
    await tester.pumpWidget(host((id) async => synced));
    await show(tester);
    expect(find.byTooltip('Show fullscreen'), findsOneWidget);
  });

  testWidgets('full screen: the song, bigger lyrics, a way out; it closes back to the card',
      (tester) async {
    await tester.pumpWidget(host((id) async => synced, position: 13));
    await show(tester);
    await tester.tap(find.byTooltip('Show fullscreen'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(LyricsLightbox), findsOneWidget);
    expect(find.text('Killing in the Name'), findsOneWidget);
    expect(find.text('Rage'), findsWidgets);
    expect(find.byTooltip('Close lyrics'), findsOneWidget);
    expect(find.text('Lyrics: LRCLIB'), findsWidgets);
    // The full-screen words are the smooth scroller (the same as the karaoke screen), in a bigger type than the card.
    expect(find.byType(StageWords), findsOneWidget);
    final big = tester.widget<Text>(find.descendant(of: find.byKey(const Key('stage-current')), matching: find.byType(Text)).first).textSpan!.style!.fontSize!;
    final small = styleOf(tester, 'First line', inside: LyricsCard).fontSize!;
    expect(big, greaterThan(small));

    await tester.tap(find.byTooltip('Close lyrics'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(LyricsLightbox), findsNothing);
    expect(find.byType(LyricsCard), findsOneWidget, reason: 'still in lyrics mode');
  });

  group('the new full-screen lyrics (the setting on)', () {
    setUp(() => SharedPreferences.setMockInitialValues({'lyric_stage_backdrop': '{"k":"plain","d":0.45}'}));

    Future<void> open(WidgetTester tester, {List<int>? seeks, int position = 13}) async {
      await tester.pumpWidget(host((id) async => synced, position: position, onSeek: seeks?.add, stage: true));
      await show(tester);
      await tester.tap(find.byTooltip('Show fullscreen'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    }

    testWidgets('the button opens the karaoke view over the same lyrics: the words, the song as the title, a bar with the background', (tester) async {
      await open(tester);
      expect(find.byType(NowPlayingLyricsStage), findsOneWidget);
      expect(find.byType(LyricsLightbox), findsNothing, reason: 'not the old view');
      expect(find.byKey(const Key('stage-current')), findsOneWidget);
      expect(find.text('First line', findRichText: true), findsWidgets);
      await tester.tap(find.byKey(const Key('stage-tap')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400)); // not until all settles: the bar hides after a while
      expect(find.byKey(const Key('stage-backdrop')), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('stage-title'))).data, contains('Killing in the Name'));
      expect(find.textContaining('Lyrics: LRCLIB'), findsOneWidget);
      await tester.tap(find.byKey(const Key('stage-close')));
      await tester.pumpAndSettle();
      expect(find.byType(NowPlayingLyricsStage), findsNothing);
      expect(find.byType(LyricsCard), findsOneWidget, reason: 'back on the card');
    });

    testWidgets('the screen stays on while the full-screen lyrics show, and is let go when they close', (tester) async {
      final before = ScreenAwake.holds;
      await open(tester);
      expect(ScreenAwake.holds, before + 1);
      await tester.tap(find.byKey(const Key('stage-tap')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400)); // not until all settles: the bar hides after a while
      await tester.tap(find.byKey(const Key('stage-close')));
      await tester.pumpAndSettle();
      expect(ScreenAwake.holds, before);
    });

    testWidgets('the queue slides in over the full-screen lyrics held upright too', (tester) async {
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 800);
      await tester.pumpWidget(host((id) async => synced, position: 13, stage: true, stagePortrait: true, queue: true));
      await show(tester);
      await tester.tap(find.byTooltip('Show fullscreen'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.byKey(const Key('stage-tap')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400)); // not until all settles: the bar hides after a while
      expect(find.byKey(const Key('stage-songs')), findsOneWidget);
      await tester.tap(find.byKey(const Key('stage-songs')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('a-queue-song')), findsOneWidget);
    });

    testWidgets('held upright it keeps the old view (the cover and the title) unless the upright setting is on; sideways always has the new one', (tester) async {
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 1;
      Future<void> openIn(Size size, {required bool stagePortrait}) async {
        tester.view.physicalSize = size;
        await tester.pumpWidget(host((id) async => synced, position: 13, stage: true, stagePortrait: stagePortrait));
        await show(tester);
        await tester.tap(find.byTooltip('Show fullscreen'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
      }

      await openIn(const Size(400, 800), stagePortrait: false);
      expect(find.byType(LyricsLightbox), findsOneWidget, reason: 'upright: the old view, with the album art and the title');
      expect(find.byType(NowPlayingLyricsStage), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await openIn(const Size(400, 800), stagePortrait: true);
      expect(find.byType(NowPlayingLyricsStage), findsOneWidget, reason: 'upright, with the setting on');
      await tester.pumpWidget(const SizedBox());
      await openIn(const Size(800, 400), stagePortrait: false);
      expect(find.byType(NowPlayingLyricsStage), findsOneWidget, reason: 'sideways: the new view');
    });

    testWidgets('the usual player buttons are on the bar: previous, play, next', (tester) async {
      final pressed = <String>[];
      await tester.pumpWidget(host((id) async => synced, stage: true, buttons: pressed));
      await show(tester);
      await tester.tap(find.byTooltip('Show fullscreen'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.byKey(const Key('stage-tap')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400)); // not until all settles: the bar hides after a while
      await tester.tap(find.byKey(const Key('stage-previous')));
      await tester.tap(find.byKey(const Key('stage-play')));
      await tester.tap(find.byKey(const Key('stage-next')));
      expect(pressed, ['previous', 'toggle', 'next']);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a tap on a line jumps the song, with a double tap', (tester) async {
      final seeks = <int>[];
      await open(tester, seeks: seeks);
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(NowPlayingLyricsStage), matching: find.text('Second line', findRichText: true)).last, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.descendant(of: find.byType(NowPlayingLyricsStage), matching: find.text('Second line', findRichText: true)).last, warnIfMissed: false);
      await tester.pump();
      expect(seeks, [20]);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('words with no times are spread over the song and it says so', (tester) async {
      final plain = ['La la', 'Lo lo'].join(String.fromCharCode(10));
      await tester.pumpWidget(host((id) async => RemoteLyrics(found: true, plain: plain, source: 'lyrics.ovh'), stage: true));
      await show(tester);
      await tester.tap(find.byTooltip('Show fullscreen'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('La la', findRichText: true), findsWidgets);
      await tester.tap(find.byKey(const Key('stage-tap')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400)); // not until all settles: the bar hides after a while
      expect(find.textContaining('only roughly in time'), findsOneWidget);
    });
  });

  testWidgets('a tap on a line in full screen jumps the song', (tester) async {
    final seeks = <int>[];
    await tester.pumpWidget(host((id) async => synced, onSeek: seeks.add));
    await show(tester);
    await tester.tap(find.byTooltip('Show fullscreen'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 900));
    await tester.tap(find.descendant(of: find.byType(LyricsLightbox), matching: find.text('Second line', findRichText: true)).last);
    await tester.pump();
    expect(seeks, [20]);
  });

  testWidgets('the full-screen view follows the song behind it', (tester) async {
    await tester.pumpWidget(host((id) async => synced, position: 1));
    await show(tester);
    await tester.tap(find.byTooltip('Show fullscreen'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Rage'), findsWidgets);
    await tester.pumpWidget(host((id) async => synced, position: 21, title: 'Bulls on Parade'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Bulls on Parade'), findsOneWidget);
  });

  testWidgets('full screen shows the messages too', (tester) async {
    await tester.pumpWidget(host((id) async => const RemoteLyrics()));
    await show(tester);
    await tester.tap(find.byTooltip('Show fullscreen'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('No lyrics found for this song.'), findsWidgets);
  });

  test('the controller asks once, and again for a new song or Try again', () async {
    var asked = 0;
    final c = LyricsController((id) async {
      asked++;
      return synced;
    });
    c.load(1);
    c.load(1);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(asked, 1);
    expect(c.lines, isNotEmpty);
    c.load(1);
    expect(asked, 1, reason: 'already there');
    c.load(2);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(asked, 2);
    c.retry();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(asked, 3);
    c.dispose();
  });

  test('a slow answer for an old song is ignored', () async {
    final c = LyricsController((id) async {
      if (id == 1) await Future<void>.delayed(const Duration(milliseconds: 80));
      return RemoteLyrics(found: true, plain: 'words $id');
    });
    c.load(1);
    c.load(2);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(c.lyrics!.plain, 'words 2');
    c.dispose();
  });
}
