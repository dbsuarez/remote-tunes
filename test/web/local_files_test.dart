import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/cloud/cloud_config_store.dart';
import 'package:remote_tunes/features/cloud/cloud_models.dart';
import 'package:remote_tunes/features/cloud/cloud_pickers.dart';
import 'package:remote_tunes/features/cloud/cloud_web_upload.dart';
import 'package:remote_tunes/web/studio/cloud_studio.dart';
import 'package:remote_tunes/web/studio/local_access.dart';
import 'package:remote_tunes/web/studio/local_files.dart';

import 'cloud_studio_test.dart' show FakeAudio;
import 'tag_reader_test.dart' show flac, mp3;

void main() {
  group('songs picked from this computer', () {
    Future<CloudCatalog> localCatalog(List<LocalSongFile> files, {int start = 0}) async =>
        (await readLocalLibrary(files, store: MemoryLocalStore(), covers: CoverCache((b, m) => 'blob:c'), start: start)).catalog;

    test('the details come from the folders and the file name', () async {
      final c = await localCatalog(const [
        LocalSongFile(name: '03 - Roads.mp3', url: 'blob:x/1', folder: 'Portishead/Dummy', size: 10),
        LocalSongFile(name: 'Daft Punk - One More Time.flac', url: 'blob:x/2'),
        LocalSongFile(name: 'plain.wav', url: 'blob:x/3', folder: 'Mixes'),
      ]);
      expect(c.songs.map((s) => s.id).toSet().length, 3, reason: 'every song has its own id');
      CloudSong named(String t) => c.songs.firstWhere((s) => s.title == t);
      final a = named('Roads');
      expect([a.title, a.artist, a.album, a.track, a.audioKey, a.sizeBytes], ['Roads', 'Portishead', 'Dummy', 3, 'blob:x/1', 10]);
      final b = named('One More Time');
      expect([b.title, b.artist, b.album], ['One More Time', 'Daft Punk', '']);
      final d = named('plain');
      expect([d.title, d.artist, d.album], ['plain', '', 'Mixes']);
    });

    test('more songs added later get ids that do not clash', () async {
      final first = await localCatalog(const [LocalSongFile(name: 'a.mp3', url: 'blob:x/1')]);
      final more = await localCatalog(const [LocalSongFile(name: 'b.mp3', url: 'blob:x/2')], start: first.songs.length);
      expect(first.changed(add: more.songs).songs.map((s) => s.id).toSet().length, 2);
    });

    test('a picked file is its own link; a bucket file still joins the public address', () {
      expect(CloudConfig.local.urlFor('blob:https://x/abc'), 'blob:https://x/abc');
      expect(const CloudConfig(publicUrl: 'https://pub.r2.dev').urlFor('songs/1.mp3'), 'https://pub.r2.dev/songs/1.mp3');
    });
  });


  group('reading the library of a folder', () {
    LocalSongFile file(String name, Uint8List bytes, {String folder = ''}) =>
        LocalSongFile(name: name, url: 'blob:x/$name', folder: folder, size: bytes.length, read: (s, e) async => bytes.sublist(s.clamp(0, bytes.length), e.clamp(0, bytes.length)));

    test('tags and covers from the files replace the guesses from the names, and an album shares one cover address', () async {
      var made = 0;
      final covers = CoverCache((b, m) => 'blob:cover/${made++}');
      final lib = await readLocalLibrary(
        [file('x.mp3', mp3(), folder: 'A/B'), file('y.mp3', mp3(), folder: 'A/B'), file('z.flac', flac())],
        store: MemoryLocalStore(),
        covers: covers,
      );
      final songs = lib.catalog.songs;
      expect(songs.map((e) => e.title), containsAll(['Roads', 'Song']));
      final mp3Songs = songs.where((e) => e.title == 'Roads').toList();
      expect(mp3Songs.length, 2);
      expect(mp3Songs.first.artist, 'Portishead');
      expect(mp3Songs.first.durationSeconds, 1);
      expect(mp3Songs.first.artKey, mp3Songs.last.artKey, reason: 'the same picture is one address');
      expect(made, 1, reason: 'the flac has the same picture bytes too');
      expect(songs.every((e) => e.artKey != null), isTrue);
      expect(lib.files.keys.toSet(), songs.map((e) => e.id).toSet());
    });

    test('what the owner changed is kept and put over the tags the next time', () async {
      final store = MemoryLocalStore();
      final covers = CoverCache((b, m) => 'blob:cover/${b.length}');
      final f = file('x.mp3', mp3());
      final first = (await readLocalLibrary([f], store: store, covers: covers)).catalog.songs.single;
      await saveLocalEdit(store, f.key, first.copyWith(title: 'My title', artist: 'Me', year: 2020));
      await saveLocalCover(store, f.key, Uint8List.fromList([0x89, 0x50, 1, 2, 3]), 'image/png');
      final again = (await readLocalLibrary([f], store: store, covers: covers)).catalog.songs.single;
      expect([again.title, again.artist, again.year, again.album], ['My title', 'Me', 2020, 'Dummy']);
      expect(again.artKey, 'blob:cover/5', reason: 'the cover the owner chose, not the one in the file');
    });

    test('a file that cannot be read still gives a song from its name', () async {
      final bad = LocalSongFile(name: 'Band - Tune.mp3', url: 'blob:x/1', read: (s, e) async => throw StateError('no'));
      final lib = await readLocalLibrary([bad], store: MemoryLocalStore(), covers: CoverCache((b, m) => 'blob:c'));
      expect([lib.catalog.songs.single.title, lib.catalog.songs.single.artist], ['Tune', 'Band']);
    });
  });

  group('sending a song of this computer to the cloud', () {
    test('the details and the cover it has here go up with it, and the cloud having it already leaves it unticked', () async {
      final covers = CoverCache((b, m) => 'blob:c/${b.length}');
      final url = covers.urlFor(Uint8List.fromList([0x89, 0x50, 1, 2]), 'image/png');
      expect(covers.picture(url)!.$2, 'image/png');
      expect(covers.picture('blob:other'), isNull);
      const song = CloudSong(id: 'local-0', title: 'Roads', artist: 'Portishead', album: 'Dummy', genre: 'Trip hop', year: 1994, track: 3, durationSeconds: 300, audioKey: 'blob:x/1');
      final file = PickedFile(name: '03 - Roads.mp3', size: 4, open: () => Stream.value([1, 2, 3, 4]));
      final fresh = localUploadCandidate(file, song, const CloudCatalog(), art: covers.picture(url)!.$1, artExt: 'png');
      expect(fresh.ticked, isTrue);
      final up = fresh.toUpload();
      expect([up.title, up.artist, up.album, up.genre, up.year, up.track, up.durationSeconds, up.ext, up.artExt], ['Roads', 'Portishead', 'Dummy', 'Trip hop', 1994, 3, 300, 'mp3', 'png']);
      expect(up.art, isNotNull);
      final there = localUploadCandidate(file, song, const CloudCatalog([CloudSong(id: 'cloud-1', title: 'Roads', artist: 'Portishead', durationSeconds: 300, audioKey: 'songs/1.mp3')]));
      expect(there.ticked, isFalse, reason: 'it seems to be in the cloud already');
      fresh.dispose();
      there.dispose();
    });
  });

  group('the offline switch in the studio', () {
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    testWidgets('with no cloud at all, files from this computer can be listed and played', (tester) async {
      tester.view.physicalSize = const Size(1300, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final audio = FakeAudio();
      var asked = <bool>[];
      await tester.pumpWidget(ProviderScope(
        overrides: [
          cloudConfigProvider.overrideWith((ref) async => const CloudConfig()),
          localSongPickerProvider.overrideWithValue(({required bool folder}) async {
            asked.add(folder);
            return const [
              LocalSongFile(name: '01 - Alpha.mp3', url: 'blob:x/1', folder: 'Band/First'),
              LocalSongFile(name: '02 - Beta.mp3', url: 'blob:x/2', folder: 'Band/First'),
            ];
          }),
        ],
        child: MaterialApp(theme: ThemeData.dark(), home: CloudStudio(audio: () => audio, modeSwitch: const SizedBox())),
      ));
      await settle(tester);
      expect(find.byKey(const Key('studio-source')), findsOneWidget, reason: 'the way to offline is there even before the cloud is set up');

      await tester.tap(find.text('Offline files'));
      await settle(tester);
      expect(find.byKey(const Key('local-pick-folder')), findsOneWidget);

      await tester.tap(find.byKey(const Key('local-pick-folder')));
      await settle(tester);
      expect(asked, [true]);
      expect(find.byKey(const Key('panel-left')), findsOneWidget, reason: 'the studio is shown over the picked songs');
      expect(find.text('Alpha'), findsWidgets);

      await tester.tap(find.text('Alpha').first);
      await settle(tester);
      expect(audio.calls, contains('source blob:x/1'), reason: 'the file itself is what plays');

      // And back online: the cloud side is as it was.
      await tester.tap(find.text('Online'));
      await settle(tester);
      expect(find.byKey(const Key('cloud-studio-setup')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });


    testWidgets('a remembered folder is listed, opens with a tap, and the songs show with their tags', (tester) async {
      tester.view.physicalSize = const Size(1300, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final access = _FakeAccess([LocalSongFile(name: 'x.mp3', url: 'blob:x/1', folder: 'Mine/Dummy', size: mp3().length, read: (s, e) async => mp3().sublist(s.clamp(0, mp3().length), e.clamp(0, mp3().length)))]);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          cloudConfigProvider.overrideWith((ref) async => const CloudConfig()),
          localSongPickerProvider.overrideWithValue(({required bool folder}) async => const []),
          localFolderAccessProvider.overrideWithValue(access),
        ],
        child: MaterialApp(theme: ThemeData.dark(), home: CloudStudio(audio: FakeAudio.new, modeSwitch: const SizedBox())),
      ));
      await settle(tester);
      await tester.tap(find.text('Offline files'));
      await settle(tester);
      expect(find.byKey(const Key('local-saved-1')), findsOneWidget, reason: 'the folder from last time is there');
      expect(access.opened, isEmpty, reason: 'nothing is read until it is tapped (the browser asks for permission then)');
      await tester.tap(find.byKey(const Key('local-saved-1')));
      await settle(tester);
      expect(access.opened, ['Music']);
      expect(find.text('Roads'), findsWidgets, reason: 'the title comes from the tag, not the file name');
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('the studio opens on the side it was on last time, and remembers a change', (tester) async {
      final saved = <bool>[];
      await tester.pumpWidget(ProviderScope(
        overrides: [
          cloudConfigProvider.overrideWith((ref) async => const CloudConfig()),
          localSongPickerProvider.overrideWithValue(({required bool folder}) async => const []),
          studioOfflineStartProvider.overrideWithValue(true),
          studioOfflineSaveProvider.overrideWithValue(saved.add),
        ],
        child: MaterialApp(theme: ThemeData.dark(), home: CloudStudio(audio: FakeAudio.new, modeSwitch: const SizedBox())),
      ));
      await tester.pump();
      expect(find.byKey(const Key('local-pick-folder')), findsOneWidget, reason: 'offline from the very first frame');
      await tester.tap(find.text('Online'));
      await settle(tester);
      expect(saved, [false]);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('the switch is not there where the browser cannot pick files', (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [cloudConfigProvider.overrideWith((ref) async => const CloudConfig())],
        child: MaterialApp(theme: ThemeData.dark(), home: CloudStudio(audio: FakeAudio.new, modeSwitch: const SizedBox())),
      ));
      await settle(tester);
      expect(find.byKey(const Key('studio-source')), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });
  });
}

class _FakeAccess implements LocalFolderAccess {
  _FakeAccess(this.files);

  final List<LocalSongFile> files;
  final opened = <String>[];

  @override
  Future<List<SavedFolder>> saved() async => const [SavedFolder(id: '1', name: 'Music')];

  @override
  Future<LocalFolderScan?> pick() async => LocalFolderScan(name: 'Music', files: files);

  @override
  Future<LocalFolderScan?> open(SavedFolder folder, {bool prompt = true}) async {
    if (!prompt) return null;
    opened.add(folder.name);
    return LocalFolderScan(name: folder.name, files: files);
  }

  @override
  Future<void> forget(SavedFolder folder) async {}
}
