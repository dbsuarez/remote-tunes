import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
}
