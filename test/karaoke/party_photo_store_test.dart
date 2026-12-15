import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:remote_tunes/features/karaoke/party_photo_store.dart';
import 'package:remote_tunes/features/karaoke/party_photos.dart';
import 'package:remote_tunes/features/karaoke/party_photos_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

Uint8List jpg() => img.encodeJpg(img.Image(width: 800, height: 600));

void main() {
  late Directory dir;
  late String root;
  var n = 0;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('photos');
    // A new folder each time: the store of a folder is kept (the screen and the guests' page share it).
    root = '${dir.path}/p${n++}';
    Directory(root).createSync();
  });
  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {
      // (Windows can hold a file a moment longer.)
    }
  });

  File put(String file) => File('$root/$file')
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(jpg());

  test('the parties, latest first, each in the order taken; loose ones last; the hidden folders are not parties', () async {
    put('2026-12-01 20-00/2026-12-01 20-10-00 Ana - Hero.jpg');
    put('2026-12-01 20-00/2026-12-01 20-05-00 Ben - Hello.jpg');
    put('2026-12-14 19-30/2026-12-14 19-40-00 Cy - Song.jpg');
    put('2026-11-01 10-00-00 Old.jpg');
    put('.thumbs/2026-12-14 19-30/2026-12-14 19-40-00 Cy - Song.jpg');
    File('$root/.hidden.txt').writeAsStringSync('');
    final parties = await PartyPhotoStore.at(root).parties();
    expect([for (final p in parties) p.folder], ['2026-12-14 19-30', '2026-12-01 20-00', null]);
    expect(parties[1].photos.map((p) => p.title), ['Ben - Hello', 'Ana - Hero']);
    expect(parties[0].at, DateTime(2026, 12, 14, 19, 30));
    expect(parties[1].bytes, greaterThan(0));
  });

  test('the small picture is made once and kept; made again only when its photo changes', () async {
    put('2026-12-14 19-30/a.jpg');
    final store = PartyPhotoStore.at(root);
    final photo = (await store.parties()).single.photos.single;
    final t = (await store.thumb(photo))!;
    expect(t.path, contains('.thumbs'));
    expect(img.decodeJpg(t.readAsBytesSync())!.width, PartyPhotoStore.thumbWidth);
    expect(File('$root/.thumbs/.nomedia').existsSync(), isTrue, reason: 'gallery apps leave the small pictures alone');
    int secs(DateTime d) => d.millisecondsSinceEpoch ~/ 1000;
    expect(secs(t.lastModifiedSync()), secs(photo.changed), reason: 'it carries its photo\'s time');
    t.writeAsBytesSync([1, 2, 3]);
    t.setLastModifiedSync(photo.changed);
    await store.thumb(photo);
    expect(t.readAsBytesSync(), [1, 2, 3], reason: 'not made again');
    final later = photo.changed.add(const Duration(minutes: 1));
    File(photo.path).setLastModifiedSync(later);
    await store.thumb((await store.parties()).single.photos.single);
    expect(t.lengthSync(), greaterThan(3), reason: 'the photo changed: made again');
    expect(secs(t.lastModifiedSync()), secs(later));
  });

  test('hidden from guests: kept in the folder, and the guests\' page leaves them out (this party\'s and earlier ones)', () async {
    put('2026-12-01 20-00/old1.jpg');
    put('2026-12-01 20-00/old2.jpg');
    put('2026-12-14 19-30/now1.jpg');
    final store = PartyPhotoStore.at(root);
    final book = PartyPhotoBook(root: root, current: '2026-12-14 19-30')
      ..add(jpg(), title: 'now1', file: '2026-12-14 19-30/now1.jpg')
      ..add(jpg(), title: 'not kept');
    await store.setHidden(['2026-12-01 20-00/old1.jpg', '2026-12-14 19-30/now1.jpg'], true);
    expect(File('$root/.hidden.txt').readAsStringSync(), contains('old1.jpg'));
    expect(book.now.map((p) => p.title), ['not kept']);
    expect((await book.earlier()).single.photos.map((p) => p.title), ['old2']);
    expect(await book.earlierJpg('2026-12-01 20-00/old1.jpg'), isNull);
    expect(await book.earlierJpg('2026-12-01 20-00/old2.jpg'), isNotNull);
    await store.setHidden(['2026-12-14 19-30/now1.jpg'], false);
    expect(book.now.map((p) => p.title), ['now1', 'not kept']);
    // Deleted on the photos screen: gone from the guests' page too.
    await store.delete([(await store.parties()).first.photos.single]);
    expect(book.now.map((p) => p.title), ['not kept']);
  });

  test('deleting takes the small pictures, the empty folders and the hidden marks too', () async {
    put('2026-12-01 20-00/a.jpg');
    final store = PartyPhotoStore.at(root);
    final photo = (await store.parties()).single.photos.single;
    await store.thumb(photo);
    await store.setHidden([photo.file], true);
    final gone = await store.delete([photo]);
    expect(gone, [photo.path]);
    expect(Directory('$root/2026-12-01 20-00').existsSync(), isFalse);
    expect(Directory('$root/.thumbs/2026-12-01 20-00').existsSync(), isFalse);
    expect(store.isHidden(photo.file), isFalse);
    expect(await store.parties(), isEmpty);
  });

  test('keeping them for: forever keeps all; last 10 parties (this one counts); 3 months; never this party', () async {
    for (var d = 1; d <= 12; d++) {
      put('2026-${d.toString().padLeft(2, '0')}-01 20-00/a.jpg');
    }
    final store = PartyPhotoStore.at(root);
    expect(await store.cleanUp(PhotoKeep.forever), isEmpty);
    expect(await store.cleanUp(PhotoKeep.last10, current: '2026-12-01 20-00'), hasLength(2), reason: 'this party and the 9 before it stay');
    expect((await store.parties()).map((p) => p.folder).last, '2026-03-01 20-00');
    await store.cleanUp(PhotoKeep.months3, current: '2026-03-01 20-00', now: DateTime(2026, 12, 15));
    expect([for (final p in await store.parties()) p.folder], ['2026-12-01 20-00', '2026-11-01 20-00', '2026-10-01 20-00', '2026-03-01 20-00']);
    expect(await photoKeep(), PhotoKeep.forever, reason: 'forever at first');
    await setPhotoKeep(PhotoKeep.months3);
    expect(await photoKeep(), PhotoKeep.months3);
  });

  group('the screen', () {
    late List<List<String>> shared;
    late List<List<String>> scanned;
    setUp(() {
      shared = [];
      scanned = [];
      PhotoActions.share = (paths) async {
        shared.add(paths);
        return true;
      };
      PhotoActions.scan = (paths) async => scanned.add(paths);
    });

    Future<void> open(WidgetTester tester, PartyPhotoStore store) async {
      tester.view.physicalSize = const Size(500, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: PartyPhotosScreen(store: store, undoFor: const Duration(seconds: 2))));
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump();
      }
    }

    testWidgets('choose several: hide from guests, share, delete with undo, then really delete', (tester) async {
      final store = PartyPhotoStore.at(root);
      await tester.runAsync(() async {
        put('2026-12-14 19-30/a.jpg');
        put('2026-12-14 19-30/b.jpg');
        put('2026-12-01 20-00/c.jpg');
      });
      await open(tester, store);
      expect(find.textContaining('3 photos from 2 parties'), findsOneWidget);
      await tester.longPress(find.byKey(const ValueKey('photo-2026-12-14 19-30/a.jpg')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('photo-2026-12-14 19-30/b.jpg')));
      await tester.pump();
      expect(find.text('2 chosen'), findsOneWidget);
      await tester.tap(find.byKey(const Key('photos-hide')));
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump();
      }
      expect(find.byKey(const Key('photo-hidden-mark')), findsNWidgets(2));
      expect(store.isHidden('2026-12-14 19-30/a.jpg'), isTrue);

      await tester.longPress(find.byKey(const ValueKey('photo-2026-12-01 20-00/c.jpg')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('photos-share')));
      await tester.pump();
      expect(shared.single.single, endsWith('c.jpg'));
      await tester.tap(find.byKey(const Key('photos-delete')));
      await tester.pump();
      expect(find.byKey(const ValueKey('photo-2026-12-01 20-00/c.jpg')), findsNothing);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Undo'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byKey(const ValueKey('photo-2026-12-01 20-00/c.jpg')), findsOneWidget);
      expect(File('$root/2026-12-01 20-00/c.jpg').existsSync(), isTrue);

      await tester.longPress(find.byKey(const ValueKey('photo-2026-12-01 20-00/c.jpg')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('photos-delete')));
      // The undo is offered 2 seconds (once the bar is up), then the file goes.
      for (var i = 0; i < 35; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      for (var i = 0; i < 15 && scanned.isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump();
      }
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump();
      }
      expect(File('$root/2026-12-01 20-00/c.jpg').existsSync(), isFalse);
      expect(scanned.last.single, endsWith('c.jpg'), reason: 'the gallery forgets it');
      expect(find.textContaining('2 photos from 1 party'), findsOneWidget);
    });

    testWidgets('a whole party is deleted after asking; nothing kept says how to keep them', (tester) async {
      final store = PartyPhotoStore.at(root);
      await tester.runAsync(() async => put('2026-12-14 19-30/a.jpg'));
      await open(tester, store);
      await tester.tap(find.byKey(const Key('photos-party-menu-2026-12-14 19-30')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('photos-delete-party')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('photos-delete-party-yes')));
      await tester.pump();
      expect(find.byKey(const Key('photos-none')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump();
      }
      expect(File('$root/2026-12-14 19-30/a.jpg').existsSync(), isFalse, reason: 'leaving the screen does the delete still waiting');
    });
  });
}
