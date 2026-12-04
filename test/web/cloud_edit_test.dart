import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:remote_tunes/features/cloud/cloud_config_store.dart';
import 'package:remote_tunes/features/cloud/cloud_models.dart';
import 'package:remote_tunes/features/cloud/cloud_pickers.dart';
import 'package:remote_tunes/features/cloud/cloud_service.dart';
import 'package:remote_tunes/features/cloud/cloud_song_edit.dart';
import 'package:remote_tunes/web/studio/cloud_studio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../cloud_library_view_test.dart' show entry;
import '../cloud_test.dart' show FakeR2, config;
import 'cloud_studio_test.dart' show FakeAudio;

/// A 1x1 PNG (what a cover is checked to be: the first bytes say PNG or JPEG).
final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');

void main() {
  late FakeR2 r2;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    r2 = FakeR2();
    r2.files['catalog.json'] = utf8.encode(jsonEncode({
      'version': 1,
      'songs': [entry('a', 'Alpha Song', album: 'First'), entry('b', 'Beta Song', album: 'First'), entry('c', 'Solo', artist: 'Bob', album: 'Other')],
      'playlists': const [],
    }));
  });

  group('the edit window', () {
    CloudSong song() => const CloudSong(id: 'a', title: 'Alpha', artist: 'Ann', album: 'First', audioKey: 'songs/a.mp3');

    Future<CloudSongEdit?> run(WidgetTester tester, {Future<Uint8List?> Function()? pick, int album = 3}) async {
      tester.view.physicalSize = const Size(600, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      CloudSongEdit? result;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showDialog<CloudSongEdit>(context: context, builder: (_) => CloudSongEditDialog(song: song(), pickCover: pick, albumSongs: album)),
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return Future.value(null).then((_) => result);
    }

    testWidgets('a new cover is chosen, shown, can go to the whole album, and comes back with the details', (tester) async {
      CloudSongEdit? result;
      tester.view.physicalSize = const Size(600, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showDialog<CloudSongEdit>(context: context, builder: (_) => CloudSongEditDialog(song: song(), pickCover: () async => png, albumSongs: 3)),
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cloud-edit-cover')), findsOneWidget);
      expect(find.byKey(const Key('cloud-edit-cover-album')), findsNothing, reason: 'nothing chosen yet');
      await tester.tap(find.byKey(const Key('cloud-edit-cover')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cloud-edit-new-cover')), findsOneWidget);
      expect(find.text('Also for the other 2 songs of this album'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('cloud-edit-title')), 'Alpha (Live)');
      await tester.tap(find.byKey(const Key('cloud-edit-save')));
      await tester.pumpAndSettle();
      expect(result!.song.title, 'Alpha (Live)');
      expect(result!.cover, png);
      expect(result!.wholeAlbum, isTrue);
    });

    testWidgets('the cover can be left alone (or taken back), and a file that is not a picture is refused', (tester) async {
      CloudSongEdit? result;
      var next = Uint8List.fromList([1, 2, 3, 4]);
      tester.view.physicalSize = const Size(600, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showDialog<CloudSongEdit>(context: context, builder: (_) => CloudSongEditDialog(song: song(), pickCover: () async => next, albumSongs: 1)),
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('cloud-edit-cover')));
      await tester.pumpAndSettle();
      expect(find.text('Pick a JPG or PNG picture.'), findsOneWidget);
      expect(find.byKey(const Key('cloud-edit-new-cover')), findsNothing);
      next = Uint8List.fromList(png);
      await tester.tap(find.byKey(const Key('cloud-edit-cover')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cloud-edit-cover-album')), findsNothing, reason: 'a song alone in its album has no others');
      await tester.tap(find.byKey(const Key('cloud-edit-cover-undo')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('cloud-edit-save')));
      await tester.pumpAndSettle();
      expect(result!.cover, isNull);
      expect(result!.wholeAlbum, isFalse);
    });

    testWidgets('where no picture can be picked it says so', (tester) async {
      await run(tester);
      expect(find.byKey(const Key('cloud-edit-cover')), findsNothing);
      expect(find.textContaining('A cover is changed from'), findsOneWidget);
    });
  });

  group('the web studio', () {
    Future<void> open(WidgetTester tester, {CloudConfig cfg = config}) async {
      tester.view.physicalSize = const Size(1300, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          cloudConfigProvider.overrideWith((ref) async => cfg),
          cloudCoverPickerProvider.overrideWithValue((_) async => png),
          cloudServiceFactoryProvider.overrideWithValue((c) {
            var n = 0;
            return CloudLibraryService(c, client: MockClient((r) async => r2.handle(r)), newId: () => 'n${++n}');
          }),
        ],
        child: MaterialApp(theme: ThemeData.dark(), home: CloudStudio(audio: FakeAudio.new, modeSwitch: const SizedBox())),
      ));
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> rowMenu(WidgetTester tester, int songNumber, String item) async {
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(find.byKey(ValueKey('song-$songNumber'))));
      await tester.pump();
      await tester.tap(find.byKey(ValueKey('song-menu-$songNumber')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(item));
      await tester.pumpAndSettle();
      await mouse.removePointer();
    }

    Future<void> done(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('a song of the cloud is edited from its menu: the details and a new cover (for the whole album) are saved', (tester) async {
      await open(tester);
      await rowMenu(tester, 1, 'Edit details and cover…');
      expect(find.text('Edit info'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('cloud-edit-title')), 'Alpha (Edited)');
      await tester.tap(find.byKey(const Key('cloud-edit-cover')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cloud-edit-cover-album')), findsOneWidget);
      await tester.tap(find.byKey(const Key('cloud-edit-save')));
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      final saved = CloudCatalog.fromJson(jsonDecode(utf8.decode(r2.files['catalog.json']!)));
      expect(saved.songs.firstWhere((s) => s.id == 'a').title, 'Alpha (Edited)');
      final art = saved.songs.where((s) => s.album == 'First').map((s) => s.artKey).toList();
      expect(art.every((k) => k != null), isTrue, reason: 'both songs of the album have the new cover');
      expect(saved.songs.firstWhere((s) => s.id == 'c').artKey, isNull, reason: 'another album is left alone');
      expect(r2.files.keys.any((k) => k.startsWith('artwork/')), isTrue, reason: 'the picture is in the bucket');
      await done(tester);
    });

    testWidgets('without the keys it says what to set up first, and nothing is changed', (tester) async {
      await open(tester, cfg: const CloudConfig(publicUrl: 'https://pub-123.r2.dev'));
      await rowMenu(tester, 1, 'Edit details and cover…');
      expect(find.text('Set up editing first'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('Edit info'), findsNothing);
      await done(tester);
    });
  });
}
