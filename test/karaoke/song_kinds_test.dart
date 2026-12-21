import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_library.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';
import 'package:remote_tunes/features/karaoke/song_kinds.dart';
import 'package:remote_tunes/features/youtube/youtube_lists.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:remote_tunes/features/karaoke/karaoke_prefs.dart';

import 'karaoke_session_test.dart' show FakeKaraokeEngine, song;

void main() {
  test('the karaoke files and the other songs go in one list by name, the files kept in their order', () {
    final others = [OtherSong('yt:b', SongKind.video, 'Bohemian', 'Queen'), OtherSong('mp3:1', SongKind.mp3, 'zebra', ''), OtherSong('mp3:2', SongKind.mp3, 'Apple', '')];
    final merged = mergedByName(['/a/Alpha.kar', '/a/Charlie.kar'], (p) => p.split('/').last.split('.').first, others);
    expect(merged, ['/a/Alpha.kar', 'mp3:2', 'yt:b', '/a/Charlie.kar', 'mp3:1']);
    expect(mergedByName(['/x.kar'], (p) => p, const []), ['/x.kar']);
    expect(OtherSong.kindOf('yt:b'), SongKind.video);
    expect(OtherSong.kindOf('mp3:2'), SongKind.mp3);
    expect(OtherSong.kindOf('/a/Alpha.kar'), SongKind.midi);
    expect(OtherSong.musicOf('mp3:12'), 12);
  });

  test('the Tube-oke videos: each once, with their names (the party list is one of the lists)', () async {
    SharedPreferences.setMockInitialValues({
      ytListsKey: jsonEncode({
        'lists': [
          {'name': 'Party songs', 'videos': ['aaaaaaaaaaa', 'bbbbbbbbbbb']},
          {'name': 'Ballads', 'videos': ['bbbbbbbbbbb', 'ccccccccccc']},
        ],
      }),
      ytTitlesKey: jsonEncode({'aaaaaaaaaaa': ['Hero', 'Mariah'], 'ccccccccccc': ['Hello', 'Adele']}),
    });
    final v = await tubeokeVideos(bundled: () async => null);
    expect([for (final s in v) s.key], ['yt:aaaaaaaaaaa', 'yt:bbbbbbbbbbb', 'yt:ccccccccccc']);
    expect(v.first.title, 'Hero');
    expect(v.first.artist, 'Mariah');
    expect(v[1].title, 'Video 2', reason: 'not known yet: by its place, under the list it is in');
    expect(v[1].artist, 'Party songs');
  });

  testWidgets('the karaoke list: All, MIDI, Videos and MP3; a video opens Tube-oke from it on, a Library song plays there', (tester) async {
    SharedPreferences.setMockInitialValues({'karaoke_folder': '/songs'});
    tester.view.physicalSize = const Size(500, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final mine = Directory.systemTemp.createTempSync('mykarmid');
    addTearDown(() => mine.deleteSync(recursive: true));
    for (final name in ['Alpha Song', 'Charlie Song']) {
      File('${mine.path}${Platform.pathSeparator}$name.kar').writeAsBytesSync(song().bytes);
    }
    final opened = <(List<String>, int)>[];
    final played = <(List<int>, int)>[];
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: KaraokeLibraryScreen(
          engine: FakeKaraokeEngine(),
          store: SoundfontStore(folder: () async => throw UnimplementedError()),
          dataFolder: '${mine.path}${Platform.pathSeparator}no-data',
          customFolder: mine.path,
          loadVideos: () async => [OtherSong('yt:v1', SongKind.video, 'Bravo Video', 'Channel'), OtherSong('yt:v2', SongKind.video, 'Delta Video', 'Channel')],
          librarySongs: () async => [(id: 7, title: 'Bravo Record', artist: 'Band')],
          playMusic: (ids, start) async => played.add((ids, start)),
          openVideos: (context, ids, start) async => opened.add((ids, start)),
        ),
      ),
    ));
    for (var i = 0; i < 100; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 40));
      if (i >= 24 && find.byType(LinearProgressIndicator).evaluate().isEmpty && find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
    }
    List<String> titles() => [
          for (final t in tester.widgetList<ListTile>(find.descendant(of: find.byKey(const Key('karaoke-list')), matching: find.byType(ListTile))))
            (t.title as Text).data!,
        ];
    expect(titles(), ['Alpha Song', 'Charlie Song'], reason: 'it opens on MIDI');
    expect(tester.widget<ChoiceChip>(find.byKey(const Key('karaoke-kind-midi'))).selected, isTrue);
    await tester.tap(find.byKey(const Key('karaoke-kind-all')));
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(titles(), ['Alpha Song', 'Bravo Record', 'Bravo Video', 'Charlie Song', 'Delta Video'], reason: 'All: one list by name');
    await tester.tap(find.byKey(const Key('karaoke-kind-video')));
    await tester.pump();
    expect(titles(), ['Bravo Video', 'Delta Video']);
    await tester.tap(find.text('Delta Video'));
    await tester.pump();
    expect(opened.single.$1, ['v1', 'v2']);
    expect(opened.single.$2, 1);
    await tester.tap(find.byKey(const Key('karaoke-kind-mp3')));
    await tester.pump();
    expect(titles(), ['Bravo Record']);
    await tester.tap(find.byKey(const Key('karaoke-kind-all')));
    await tester.enterText(find.byKey(const Key('karaoke-search')), 'bravo');
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(titles(), ['Bravo Record', 'Bravo Video']);
    await tester.tap(find.text('Bravo Record'));
    await tester.pump();
    expect(played.single.$1, [7]);
    expect(played.single.$2, 7);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('turned off: only the karaoke songs, and the videos and the Library are not read', (tester) async {
    SharedPreferences.setMockInitialValues({'karaoke_folder': '/songs', karaokeShowOthersKey: false});
    final mine = Directory.systemTemp.createTempSync('mykarmid');
    addTearDown(() => mine.deleteSync(recursive: true));
    File('${mine.path}${Platform.pathSeparator}Alpha Song.kar').writeAsBytesSync(song().bytes);
    var read = 0;
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: KaraokeLibraryScreen(
          engine: FakeKaraokeEngine(),
          store: SoundfontStore(folder: () async => throw UnimplementedError()),
          dataFolder: '${mine.path}${Platform.pathSeparator}no-data',
          customFolder: mine.path,
          loadVideos: () async {
            read++;
            return [OtherSong('yt:v1', SongKind.video, 'Bravo Video', 'Channel')];
          },
          librarySongs: () async {
            read++;
            return [(id: 7, title: 'Bravo Record', artist: 'Band')];
          },
          playMusic: (ids, start) async {},
          openVideos: (context, ids, start) async {},
        ),
      ),
    ));
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 40));
    }
    expect(read, 0);
    expect(find.byKey(const Key('karaoke-kind-all')), findsNothing);
    expect(find.text('Alpha Song'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
