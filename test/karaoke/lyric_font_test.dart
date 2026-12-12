import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_prefs.dart' show tvLook;
import 'package:remote_tunes/features/karaoke/lyric_font.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory dir;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('fonts');
    for (final n in ['Zed Bold.otf', 'papa yo.ttf', 'notes.txt']) {
      File('${dir.path}/$n').writeAsBytesSync([1, 2, 3]);
    }
    lyricFontFolder = dir.path;
    LyricFont.family.value = null;
    LyricFont.sent = null;
  });

  tearDown(() {
    lyricFontFolder = defaultFontFolder;
    try {
      dir.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows keeps a file open a moment after it was read
    }
  });

  test('only font files are listed, by name, and shown without the extension', () {
    expect(LyricFont.files(), ['papa yo.ttf', 'Zed Bold.otf']);
    expect(LyricFont.labelOf('Zed Bold.otf'), 'Zed Bold');
    lyricFontFolder = '${dir.path}/nope';
    expect(LyricFont.files(), isEmpty);
  });

  test('the original is the default; a chosen font gives a family; none or a missing file is the original', () async {
    await LyricFont.ensureLoaded();
    expect(LyricFont.family.value, isNull);
    await LyricFont.choose('Zed Bold.otf');
    expect(LyricFont.family.value, startsWith('rt-lyric-'));
    expect(await LyricFont.chosen(), 'Zed Bold.otf');
    await LyricFont.choose('');
    expect(LyricFont.family.value, isNull);
    await LyricFont.choose('gone.ttf');
    expect(LyricFont.family.value, isNull);
  });

  testWidgets('the dialog offers the original and each font, and keeps what is picked', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (c) => TextButton(onPressed: () => showLyricFontDialog(c), child: const Text('go')))));
    await tester.tap(find.text('go'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('font-original')), findsOneWidget);
    expect(find.byKey(const Key('font-papa yo.ttf')), findsOneWidget);
    expect(find.byKey(const Key('font-Zed Bold.otf')), findsOneWidget);
    await tester.tap(find.byKey(const Key('font-papa yo.ttf')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 400));
    expect((await SharedPreferences.getInstance()).getString(karaokeLyricFontKey), 'papa yo.ttf');
  });

  test('the pixel fonts come with the app, and only they are sent to a TV', () async {
    await LyricFont.choose('builtin:pixel');
    expect(LyricFont.family.value, 'LyricsPixel');
    expect(await lyricFontLabel(), 'Pixel');
    expect((await tvLook())['lf'], 'LyricsPixel');
    await LyricFont.choose('builtin:arcade');
    expect(LyricFont.family.value, 'LyricsArcade');
    expect((await tvLook())['lf'], 'LyricsArcade');
    await LyricFont.choose('Zed Bold.otf');
    expect((await tvLook()).containsKey('lf'), isFalse, reason: 'a TV has not the phone own fonts');
  });

  test('a TV draws what the phone sent, and an unknown family is the original', () async {
    expect(knownLyricFamily('LyricsArcade'), 'LyricsArcade');
    expect(knownLyricFamily('Comic Sans'), isNull);
    expect(knownLyricFamily(null), isNull);
    SharedPreferences.setMockInitialValues({karaokeLyricFontKey: 'builtin:pixel'});
    LyricFont.sent = 'LyricsArcade';
    await LyricFont.ensureLoaded();
    expect(LyricFont.family.value, 'LyricsArcade', reason: 'the stage opening must not undo the phone choice');
    LyricFont.sent = '';
    await LyricFont.ensureLoaded();
    expect(LyricFont.family.value, isNull);
  });

  testWidgets('the dialog offers Pixel and Arcade', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (c) => TextButton(onPressed: () => showLyricFontDialog(c), child: const Text('go')))));
    await tester.tap(find.text('go'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('font-builtin:pixel')), findsOneWidget);
    expect(find.byKey(const Key('font-builtin:arcade')), findsOneWidget);
    await tester.tap(find.byKey(const Key('font-builtin:arcade')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 400));
    expect((await SharedPreferences.getInstance()).getString(karaokeLyricFontKey), 'builtin:arcade');
    expect(LyricFont.family.value, 'LyricsArcade');
  });
}
