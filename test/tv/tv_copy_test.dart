import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/core/file_access.dart';
import 'package:remote_tunes/core/keep_alive.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';
import 'package:remote_tunes/features/tv/tv_copy.dart';
import 'package:remote_tunes/features/tv/tv_copy_screen.dart';
import 'package:remote_tunes/features/tv/tv_display_server.dart';
import 'package:remote_tunes/features/tv/tv_link.dart';
import 'package:remote_tunes/features/tv/tv_log.dart';
import 'package:remote_tunes/features/tv/tv_protocol.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../karaoke/karaoke_session_test.dart' show FakeKaraokeEngine;

class _Files extends FileAccess {
  bool writable = true;
  var opened = 0;
  @override
  Future<bool> canWriteAll() async => writable;
  @override
  Future<({int free, int total})?> space([String path = '']) async => (free: 3000000000, total: 8000000000);
  @override
  Future<void> openSettings() async => opened++;
}

void _write(String root, String rel, int size, [int byte = 7]) {
  File('$root/$rel')
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(List<int>.filled(size, byte));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  late String phone, tv;

  setUp(() {
    HttpOverrides.global = null;
    tmp = Directory.systemTemp.createTempSync('tvcopy');
    phone = '${tmp.path}/phone'.replaceAll('\\', '/');
    tv = '${tmp.path}/tv'.replaceAll('\\', '/');
    Directory(phone).createSync();
    Directory(tv).createSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  test('only what the TV lacks is copied, of the folders and fonts chosen', () {
    final todo = toCopy(
      {'DATA/a.dat': 10, 'BGV/v.mp4': 20, 'SF/reyna se.sf2': 30, 'SF/other.sf2': 40, 'MyKarMid/s.kar': 5},
      {'DATA/a.dat': 10, 'MyKarMid/s.kar': 4},
      folders: {'DATA', 'MyKarMid'},
      fonts: {'SF/reyna se.sf2'},
    );
    expect(todo.map((f) => f.rel), unorderedEquals(['SF/reyna se.sf2', 'MyKarMid/s.kar']));
  });

  test('videos and pictures left out by hand are not copied', () {
    final todo = toCopy(
      {'BGV/a.mp4': 20, 'BGV/Party/b.mp4': 30, 'BGP/x.jpg': 5},
      const {},
      folders: {'BGV', 'BGP'},
      fonts: const {},
      skip: {'BGV/Party/b.mp4', 'BGP/x.jpg'},
    );
    expect(todo.map((f) => f.rel), ['BGV/a.mp4']);
  });

  test('the two party fonts are the ones ticked at first', () {
    expect(tvCopyFontWanted('SF/platinum major. hd 10 soundbank sf2 (custom made by jc).sf2'), isTrue);
    expect(tvCopyFontWanted('SF/Reyna SE.sf2'), isTrue);
    expect(tvCopyFontWanted('SF/GeneralUser.sf2'), isFalse);
  });

  test('filesUnder leaves out unfinished copies', () {
    _write(phone, 'DATA/a.dat', 3);
    _write(phone, 'DATA/b.dat.part', 3);
    _write(phone, 'Other/x', 3);
    expect(filesUnder(phone, ['DATA', 'BGV']), {'DATA/a.dat': 3});
  });

  test('the copier fetches the files, goes on from a part, and the server wants its key', () async {
    _write(phone, 'DATA/a.dat', 3000, 1);
    _write(phone, 'BGV/sub/v.mp4', 200000, 2);
    _write(tv, 'BGV/sub/v.mp4.part', 50000, 2);
    final server = TvCopyServer(['$phone/DATA/a.dat', '$phone/BGV/sub/v.mp4']);
    final port = await server.start();
    addTearDown(server.stop);
    final seen = <CopyProgress>[];
    final r = await TvCopier(
      root: tv,
      base: 'http://127.0.0.1:$port',
      key: server.key,
      files: const [(i: 0, rel: 'DATA/a.dat', size: 3000), (i: 1, rel: 'BGV/sub/v.mp4', size: 200000)],
      onProgress: seen.add,
      every: Duration.zero,
    ).run();
    expect(r, (ok: 2, failed: 0));
    expect(File('$tv/DATA/a.dat').readAsBytesSync(), File('$phone/DATA/a.dat').readAsBytesSync());
    expect(File('$tv/BGV/sub/v.mp4').lengthSync(), 200000);
    expect(File('$tv/BGV/sub/v.mp4.part').existsSync(), isFalse);
    expect(seen.last, (done: 203000, total: 203000, file: 'BGV/sub/v.mp4', n: 2, of: 2));

    final told = <String>[];
    final refused = TvCopier(root: '$tv/x', base: 'http://127.0.0.1:$port', key: 'nope', files: const [(i: 0, rel: 'a', size: 3000)], onProgress: (_) {}, onProblem: (f, why) => told.add('$f $why'));
    final wrong = await refused.run();
    expect(wrong, (ok: 0, failed: 1));
    expect(refused.firstProblem, 'a: the phone answered 403', reason: 'why it did not come is kept for the log');
    expect(told, ['a the phone answered 403', 'a the phone answered 403', 'a the phone answered 403']);
    expect(File('$tv/x/a').existsSync(), isFalse);
  });

  test('a file of the same size but changed (another time on both sides) is copied again; without times, size only', () {
    final phone = {'DATA/songs.rtidx': 10, 'DATA/a.mid': 5};
    final tv = {'DATA/songs.rtidx': 10, 'DATA/a.mid': 5};
    final folders = {'DATA'};
    expect(toCopy(phone, tv, folders: folders, fonts: const {}), isEmpty, reason: 'no times: as before');
    final got = toCopy(phone, tv, folders: folders, fonts: const {}, phoneTimes: const {'DATA/songs.rtidx': 9000000, 'DATA/a.mid': 1000}, tvTimes: const {'DATA/songs.rtidx': 1000, 'DATA/a.mid': 2500});
    expect(got.map((f) => f.rel), ['DATA/songs.rtidx']);
    expect(toCopy(phone, tv, folders: folders, fonts: const {}, phoneTimes: const {'DATA/a.mid': 9000000}), isEmpty, reason: 'an older TV sends no times');
    expect(tvTimesOf({'DATA/a.mid': 5, 'bad': 'x'}), {'DATA/a.mid': 5});
  });

  test('the server hands out its list with its key only, and none when it has no list', () async {
    final server = TvCopyServer(const [], list: () => {'name': 'Ana', 'files': [[0, 'DATA/a', 3, 1000]]});
    final port = await server.start();
    addTearDown(server.stop);
    final bare = TvCopyServer(const []);
    final bp = await bare.start();
    addTearDown(bare.stop);
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    Future<(int, String)> get(int p, String path) async {
      final r = await (await client.getUrl(Uri.parse('http://127.0.0.1:$p$path'))).close();
      return (r.statusCode, await r.transform(utf8.decoder).join());
    }

    final ok = await get(port, '/list?k=${server.key}');
    expect(ok.$1, 200);
    expect(jsonDecode(ok.$2), {'name': 'Ana', 'files': [[0, 'DATA/a', 3, 1000]]});
    expect((await get(port, '/list?k=bad')).$1, 403);
    expect((await get(bp, '/list?k=${bare.key}')).$1, 404);
  });

  test('the copier gives each file the time it has on the other phone, also one already here', () async {
    _write(phone, 'DATA/a.dat', 3000, 1);
    _write(phone, 'DATA/b.dat', 10, 2);
    _write(tv, 'DATA/b.dat', 10, 2);
    final server = TvCopyServer(['$phone/DATA/a.dat', '$phone/DATA/b.dat']);
    final port = await server.start();
    addTearDown(server.stop);
    const when = 1700000000000;
    final r = await TvCopier(
      root: tv,
      base: 'http://127.0.0.1:$port',
      key: server.key,
      files: const [(i: 0, rel: 'DATA/a.dat', size: 3000), (i: 1, rel: 'DATA/b.dat', size: 10)],
      modifiedOf: const {'DATA/a.dat': when, 'DATA/b.dat': when + 5000},
      onProgress: (_) {},
    ).run();
    expect(r, (ok: 2, failed: 0));
    expect(File('$tv/DATA/a.dat').lastModifiedSync().millisecondsSinceEpoch, when);
    expect(File('$tv/DATA/b.dat').lastModifiedSync().millisecondsSinceEpoch, when + 5000);
  });

  group('through the link', () {
    late TvDisplayServer server;
    late _Files files;
    late TvLink link;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      TvLink.keepAlive = const NoKeepAlive();
      files = _Files();
      server = TvDisplayServer(
        engine: FakeKaraokeEngine()..tick = 0,
        store: SoundfontStore(folder: () async => throw UnimplementedError()),
        name: 'Living room',
        newPin: () => '1234',
        wrongWait: Duration.zero,
        copyRoot: tv,
        files: files,
        log: TvLog(),
      );
      final port = await server.start(port: 0);
      link = await TvLink.connect('127.0.0.1', port, phoneName: 'Phone', pin: '1234');
    });
    tearDown(() async {
      await link.release();
      await server.stop();
    });

    Future<Map<String, Object?>> next(String kind) => link.messages.firstWhere((m) => m['t'] == kind).timeout(const Duration(seconds: 10));

    test('the TV tells its room and what it has, and fetches what the phone hands out', () async {
      _write(tv, 'DATA/a.dat', 4);
      var said = next(TvFrom.space);
      link.send(TvTo.spaceAsk);
      final space = await said;
      expect(space['writable'], isTrue);
      expect(space['free'], 3000000000);
      expect(space['files'], [
        ['DATA/a.dat', 4],
      ]);

      _write(phone, 'MyKarMid/one.kar', 1234);
      final hand = TvCopyServer(['$phone/MyKarMid/one.kar']);
      final port = await hand.start();
      addTearDown(hand.stop);
      said = next(TvFrom.copied);
      link.send(TvTo.copy, {
        'port': port,
        'key': hand.key,
        'files': [
          [0, 'MyKarMid/one.kar', 1234],
          [1, '../outside', 1],
        ],
      });
      final done = await said;
      expect(done['ok'], 1);
      expect(done['failed'], 0);
      expect(File('$tv/MyKarMid/one.kar').lengthSync(), 1234);
      expect(File('${tmp.path}/outside').existsSync(), isFalse);
      expect(server.display.copy?['over'], isTrue);
    });

    test('a TV that may not write says so, and can be asked to open its settings', () async {
      files.writable = false;
      final said = next(TvFrom.space);
      link.send(TvTo.spaceAsk);
      expect((await said)['writable'], isFalse);
      link.send(TvTo.access);
      for (var i = 0; i < 50 && files.opened == 0; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(files.opened, 1);
    });
  });
}
