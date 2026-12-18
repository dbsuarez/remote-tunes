import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/core/keep_alive.dart';
import 'package:remote_tunes/features/karaoke/karaoke_zip.dart';
import 'package:remote_tunes/features/karaoke/karaoke_zip_dialog.dart';

void main() {
  late Directory dir;
  late String root;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('karaoke_zip');
    root = '${dir.path}/RemoteTunes';
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Uint8List noise(int n) {
    final r = Random(1);
    return Uint8List.fromList(List.generate(n, (_) => r.nextInt(256)));
  }

  File zipOf(Map<String, List<int>> files, {bool squeeze = true}) {
    final a = Archive();
    files.forEach((name, bytes) => a.addFile(ArchiveFile(name, bytes.length, Uint8List.fromList(bytes))..compression = squeeze ? CompressionType.deflate : CompressionType.none));
    return File('${dir.path}/k.zip')..writeAsBytesSync(ZipEncoder().encode(a));
  }

  File here(String place) => File('$root/$place');

  test('where a file goes', () {
    expect(karaokePlaceOf('RemoteTunes/data/songs.rtpack'), 'DATA/songs.rtpack');
    expect(karaokePlaceOf(r'bgv\MTV\a b.mp4'), 'BGV/MTV/a b.mp4');
    expect(karaokePlaceOf('vocal numbers/1.mp3'), 'Vocal Numbers/1.mp3');
    expect(karaokePlaceOf('dlc_02.rtidx'), 'MyPacks/dlc_02.rtidx');
    expect(karaokePlaceOf('x/songs.rtpack'), 'DATA/songs.rtpack');
    expect(karaokePlaceOf('a.SF3'), 'SF/a.SF3');
    expect(karaokePlaceOf('RemoteTunes/Applause/clap.mp3'), 'Sounds/clap.mp3');
    expect(karaokePlaceOf('sounds/90 to 99.mp3'), 'Sounds/90 to 99.mp3');
    for (final bad in ['notes.txt', '../BGV/a.mp4', 'BGV/../../a.mp4', r'BGV\..\..\a.mp4', 'BGV/c:/a.mp4', 'BGV/.hidden', '__MACOSX/BGV/a.mp4', 'BGV/Thumbs.db', '/', '']) {
      expect(karaokePlaceOf(bad), isNull, reason: bad);
    }
  });

  for (final squeeze in [true, false]) {
    test('the files come out as they went in (${squeeze ? 'squeezed' : 'not squeezed'})', () async {
      final big = noise(700000), plain = Uint8List(900000);
      final zip = zipOf({'data/songs.rtidx': [1, 2], 'data/songs.rtpack': big, 'bgv/View/á.mp4': plain, 'Score/empty.mp3': [], 'readme.txt': [1]}, squeeze: squeeze);
      final plan = await planKaraokeZip(zip, root: root);
      expect(plan.unknown, 1);
      expect(plan.folders, {'DATA': 2, 'BGV': 1, 'Sounds': 1}, reason: 'an old Score folder goes to Sounds');
      expect(plan.add.last.$2, 'DATA/songs.rtidx', reason: 'the list of the pack is last');
      var last = 0;
      expect(await addKaraokeZip(plan, root: root, progress: (n) => last = n), 4);
      expect(last, plan.bytes);
      expect(here('DATA/songs.rtpack').readAsBytesSync(), big);
      expect(here('BGV/View/á.mp4').readAsBytesSync(), plain);
      expect(here('Sounds/empty.mp3').lengthSync(), 0);
      expect(Directory(root).listSync(recursive: true).where((e) => e.path.endsWith('.part')), isEmpty);
      final again = await planKaraokeZip(zip, root: root);
      expect((again.add.length, again.kept), (0, 4));
    });
  }

  test('a file that is here is never replaced, and a song pack of its own stays whole', () async {
    here('SF/a.sf2')
      ..createSync(recursive: true)
      ..writeAsBytesSync([9, 9]);
    // One half of a pack that is another one: the half in the zip would not fit it.
    here('MyPacks/dlc.rtpack')
      ..createSync(recursive: true)
      ..writeAsBytesSync([7]);
    final plan = await planKaraokeZip(zipOf({'SF/a.sf2': [1, 2, 3], 'MyPacks/dlc.rtidx': [1], 'MyPacks/dlc.rtpack': [1, 2], 'Fonts/f.ttf': [4]}), root: root);
    expect([for (final a in plan.add) a.$2], ['Fonts/f.ttf']);
    expect(plan.kept, 3);
    await addKaraokeZip(plan, root: root);
    expect(here('SF/a.sf2').readAsBytesSync(), [9, 9]);
    expect(here('MyPacks/dlc.rtidx').existsSync(), isFalse);
  });

  test('a pack of which half was copied goes on', () async {
    here('DATA/songs.rtpack')
      ..createSync(recursive: true)
      ..writeAsBytesSync([1, 2]);
    final plan = await planKaraokeZip(zipOf({'DATA/songs.rtidx': [1], 'DATA/songs.rtpack': [1, 2]}), root: root);
    expect([for (final a in plan.add) a.$2], ['DATA/songs.rtidx']);
  });

  test('a damaged zip is said so, and leaves nothing behind', () async {
    final zip = zipOf({'BGV/a.mp4': noise(5000)}, squeeze: false);
    final bytes = zip.readAsBytesSync();
    bytes[2000] ^= 0xff;
    zip.writeAsBytesSync(bytes);
    final plan = await planKaraokeZip(zip, root: root);
    await expectLater(addKaraokeZip(plan, root: root), throwsA(isA<KaraokeZipException>()));
    expect(Directory('$root/BGV').listSync(), isEmpty);
    // Cut short (a download that did not finish), and not a zip at all.
    zip.writeAsBytesSync(bytes.sublist(0, 3000));
    await expectLater(planKaraokeZip(zip, root: root), throwsA(isA<KaraokeZipException>()));
    zip.writeAsBytesSync([]);
    await expectLater(planKaraokeZip(zip, root: root), throwsA(isA<KaraokeZipException>()));
  });

  test('it can be stopped', () async {
    final plan = await planKaraokeZip(zipOf({'BGV/a.mp4': noise(5000)}), root: root);
    await expectLater(addKaraokeZip(plan, root: root, stopped: () => true), throwsA(isA<KaraokeZipStopped>()));
    expect(Directory('$root/BGV').listSync(), isEmpty);
  });

  group('the dialog', () {
    const item = ZipItem(name: 'x', method: 0, flags: 0, crc: 0, packed: 0, size: 3 * 1024 * 1024, offset: 0);
    KaraokeZipPlan planOf(List<String> places, {int kept = 0}) => KaraokeZipPlan(zip: File('x.zip'), add: [for (final p in places) (item, p)], kept: kept, unknown: 0);

    Future<List<bool>> open(WidgetTester tester, KaraokeZipDialog dialog) async {
      final results = <bool>[];
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => results.add(await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => dialog) ?? false),
            child: const Text('go'),
          ),
        ),
      ));
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      return results;
    }

    testWidgets('says what is in it, copies, and offers to delete the zip', (tester) async {
      final copy = Completer<int>();
      String? deleted;
      void Function(int)? told;
      final results = await open(
        tester,
        KaraokeZipDialog(
          path: '/x/basic.zip',
          keepAlive: const NoKeepAlive(),
          plan: (_) async => planOf(['DATA/songs.rtpack', 'BGV/a.mp4', 'BGV/b.mp4'], kept: 1),
          add: (_, {progress, stopped}) {
            told = progress;
            return copy.future;
          },
          delete: (path) async => deleted = path,
        ),
      );
      expect(find.text('• The song pack'), findsOneWidget);
      expect(find.text('• Background videos (2 files)'), findsOneWidget);
      expect(find.text('It needs 9 MB of free space.'), findsOneWidget);
      expect(find.textContaining('1 file is already on this phone'), findsOneWidget);
      await tester.tap(find.byKey(const Key('kzip-add')));
      await tester.pump();
      told!(3 * 1024 * 1024);
      await tester.pump();
      expect(find.textContaining('33%'), findsOneWidget);
      // The back button does not leave a copy half done.
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.byType(KaraokeZipDialog), findsOneWidget);
      copy.complete(3);
      await tester.pumpAndSettle();
      expect(find.textContaining('3 files added'), findsOneWidget);
      await tester.tap(find.byKey(const Key('kzip-delete')));
      await tester.pumpAndSettle();
      expect(deleted, '/x/basic.zip');
      expect(results, [true]);
    });

    testWidgets('a full phone is said so, and the zip is not offered for deletion', (tester) async {
      final results = await open(
        tester,
        KaraokeZipDialog(
          path: '/x/basic.zip',
          keepAlive: const NoKeepAlive(),
          plan: (_) async => planOf(['BGV/a.mp4']),
          add: (_, {progress, stopped}) async => throw const FileSystemException('write', 'x', OSError('No space', 28)),
        ),
      );
      await tester.tap(find.byKey(const Key('kzip-add')));
      await tester.pumpAndSettle();
      expect(find.textContaining('The phone is full'), findsOneWidget);
      expect(find.byKey(const Key('kzip-delete')), findsNothing);
      await tester.tap(find.byKey(const Key('kzip-close')));
      await tester.pumpAndSettle();
      expect(results, [true]);
    });

    testWidgets('nothing to add', (tester) async {
      await open(tester, KaraokeZipDialog(path: '/x/a.zip', keepAlive: const NoKeepAlive(), plan: (_) async => planOf([])));
      expect(find.text('There are no karaoke files in that zip.'), findsOneWidget);
      await tester.tap(find.byKey(const Key('kzip-close')));
      await tester.pumpAndSettle();
      await open(tester, KaraokeZipDialog(path: '/x/a.zip', keepAlive: const NoKeepAlive(), plan: (_) async => planOf([], kept: 2)));
      expect(find.text('You already have all the karaoke files in it.'), findsOneWidget);
    });
  });
}
