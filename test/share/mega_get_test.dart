import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/share/mega_crypto.dart';
import 'package:remote_tunes/features/share/mega_folder.dart';
import 'package:remote_tunes/features/share/mega_get.dart';

import 'mega_fake.dart';

void main() {
  late Directory root;
  late MegaFake fake;
  final song = List.generate(5000, (i) => (i * 31) % 256);
  final clap = List.generate(700, (i) => (i * 7) % 256);

  setUp(() async {
    root = Directory.systemTemp.createTempSync('mega_get');
    fake = MegaFake.build({'DATA/a.kar': song, 'Sounds/clap.mp3': clap, 'MyKarMid/b.kar': [1, 2, 3]});
    await fake.serve();
  });
  tearDown(() async {
    await fake.close();
    root.deleteSync(recursive: true);
  });

  Future<List<MegaFile>> list() async => ((await fetchMegaFolder(fake.link, api: fake.api)) as MegaOk<MegaFolder>).value.files;

  test('the files come decrypted to their bytes and each is recorded', () async {
    final taken = <String, int>{};
    final files = await list();
    final r = await MegaCopier(root: root.path, link: fake.link, files: files, api: fake.api, onProgress: (_) {}, onTaken: (rel, ts) => taken[rel] = ts, builtIn: const {}).run();
    expect(r, (ok: 3, failed: 0, limit: false));
    expect(File('${root.path}/DATA/a.kar').readAsBytesSync(), song);
    expect(File('${root.path}/Sounds/clap.mp3').readAsBytesSync(), clap);
    expect(taken, {'DATA/a.kar': 1700000000, 'Sounds/clap.mp3': 1700000000, 'MyKarMid/b.kar': 1700000000});
    expect(root.listSync(recursive: true).where((e) => e.path.endsWith('.part')), isEmpty);
  });

  test('goes on from a part cut at an odd byte', () async {
    final files = (await list()).where((f) => f.rel == 'DATA/a.kar').toList();
    File('${root.path}/DATA/a.kar.${files.single.ts}.part')
      ..createSync(recursive: true)
      ..writeAsBytesSync(song.sublist(0, 1001));
    // A part of an older upload of the file is dropped.
    File('${root.path}/DATA/a.kar.1600000000.part').writeAsBytesSync([1, 2]);
    final r = await MegaCopier(root: root.path, link: fake.link, files: files, api: fake.api, onProgress: (_) {}, onTaken: (_, _) {}).run();
    expect(r.ok, 1);
    expect(fake.ranges, ['bytes=1001-']);
    expect(File('${root.path}/DATA/a.kar').readAsBytesSync(), song);
    expect(File('${root.path}/DATA/a.kar.1600000000.part').existsSync(), isFalse);
  });

  test('a replaced file comes again over the one here', () async {
    File('${root.path}/DATA/a.kar')
      ..createSync(recursive: true)
      ..writeAsBytesSync(List.filled(song.length, 9));
    final files = (await list()).where((f) => f.rel == 'DATA/a.kar').toList();
    await MegaCopier(root: root.path, link: fake.link, files: files, api: fake.api, onProgress: (_) {}, onTaken: (_, _) {}).run();
    expect(File('${root.path}/DATA/a.kar').readAsBytesSync(), song);
  });

  test('a sound the app has built in is deleted when it comes, and still recorded', () async {
    final taken = <String>[];
    final dropped = <String, int>{};
    final r = await MegaCopier(
      root: root.path,
      link: fake.link,
      files: await list(),
      api: fake.api,
      onProgress: (_) {},
      onTaken: (rel, ts) {
        taken.add(rel);
        if (ts < 0) dropped[rel] = ts;
      },
      builtIn: {md5.convert(clap).toString()},
    ).run();
    expect(r.ok, 3);
    expect(File('${root.path}/Sounds/clap.mp3').existsSync(), isFalse);
    expect(taken, contains('Sounds/clap.mp3'));
    expect(dropped, {'Sounds/clap.mp3': -1700000000});
  });

  test("MEGA's limit stops the whole copy at once", () async {
    fake.limitAfter = 0;
    final r = await MegaCopier(root: root.path, link: fake.link, files: await list(), api: fake.api, onProgress: (_) {}, onTaken: (_, _) {}).run();
    expect(r, (ok: 0, failed: 0, limit: true));
    expect(fake.downloads, 1);
  });

  test('copyMega runs it in its own isolate, tells how it goes, and records', () async {
    final taken = <String>[];
    var told = 0;
    final job = copyMega(root: root.path, link: fake.link, files: await list(), api: fake.api, onProgress: (_) => told++, onTaken: (rel, _) => taken.add(rel));
    final r = await job.run;
    expect(r, (ok: 3, failed: 0, limit: false));
    expect(told, greaterThan(0));
    expect(taken.toSet(), {'DATA/a.kar', 'Sounds/clap.mp3', 'MyKarMid/b.kar'});
    expect(File('${root.path}/DATA/a.kar').readAsBytesSync(), song);
  });

  test('copyMega stops when told', () async {
    final big = MegaFake.build({for (var i = 0; i < 30; i++) 'DATA/$i.kar': Uint8List(200000)});
    await big.serve();
    final files = ((await fetchMegaFolder(big.link, api: big.api)) as MegaOk<MegaFolder>).value.files;
    final job = copyMega(root: root.path, link: big.link, files: files, api: big.api, onProgress: (_) {}, onTaken: (_, _) {});
    job.stop();
    final r = await job.run;
    expect(r.ok, lessThan(30));
    await big.close();
  });

  test('the CTR is quick enough', () {
    final key = Uint8List(16), iv = Uint8List(8);
    final data = Uint8List(8 << 20);
    final w = Stopwatch()..start();
    MegaCtr(key, iv, 0).process(data);
    // ignore: avoid_print
    print('CTR: ${(8 / w.elapsedMilliseconds * 1000).toStringAsFixed(1)} MB/s');
  });
}
