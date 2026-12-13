import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/core/file_access.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';
import 'package:remote_tunes/features/tv/tv_display_server.dart';
import 'package:remote_tunes/features/tv/tv_home.dart';
import 'package:remote_tunes/features/tv/tv_link.dart';
import 'package:remote_tunes/features/tv/tv_log.dart';
import 'package:remote_tunes/features/tv/tv_log_file.dart';
import 'package:remote_tunes/features/tv/tv_protocol.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../karaoke/karaoke_session_test.dart' show FakeKaraokeEngine;

class _Access extends FileAccess {
  const _Access(this.yes);
  final bool yes;
  @override
  Future<bool> canWriteAll() async => yes;
}

void main() {
  test('a problem the app goes on without is in the log, without the key of an address', () {
    TvLog.instance = TvLog();
    logProblem('sending a song', 'no answer from http://192.168.1.5:99/cast/audio/1?k=SECRET');
    expect(TvLog.instance.lines.single, contains('problem, sending a song'));
    expect(TvLog.instance.lines.single, isNot(contains('SECRET')));
  });

  test('how a link began and the problems stay when a busy hour fills the log', () {
    final log = TvLog();
    log.add('connecting to the TV at 192.168.1.9, with the four digits', sticky: true);
    log.add('problem, playing the background video x.mp4: ${'decoder said no ' * 40}');
    for (var i = 0; i < TvLog.keep + 50; i++) {
      log.add('sent kqueue $i');
    }
    expect(log.lines, hasLength(TvLog.keep));
    expect(log.lines.first, contains('connecting to the TV'));
    expect(log.lines[1], contains('problem, playing the background video'));
    expect(log.lines[1].length, greaterThan(400), reason: 'a problem is kept whole enough to say why');
    expect(log.lines.last, contains('sent kqueue ${TvLog.keep + 49}'));
  });

  group('what is remembered', () {
    late TvLog log;
    setUp(() => log = TvLog(now: () => DateTime(2026, 12, 10, 9, 5, 3, 7)));

    test('the titles that are sent, with the time', () {
      log.message({
        't': TvTo.castQueue,
        'items': [
          {'id': 1, 't': 'All Out of Love', 'a': 'Air Supply'},
        ],
      }, out: true);
      expect(log.lines.single, '09:05:03.007  sent castQueue items=1[{id: 1, t: "All Out of Love", a: "Air Supply"}]');
    });

    test('no code, token, key or address of a song', () {
      log
        ..message({'t': 'hello', 'pin': '4711', 'token': 'TOKENTOKEN'}, out: true)
        ..message({'t': TvTo.cast, 'title': 'One', 'path': '/cast/audio/1', 'key': 'SECRETKEY', 'url': 'https://cloud.example/a.mp3?sig=SIGNED', 'artUrl': 'https://cloud.example/b.png?sig=SIGNED'}, out: true)
        ..message({'t': 'x', 'in': {'key': 'SECRETKEY', 'list': [{'token': 'TOKENTOKEN'}]}}, out: false)
        ..add('problem: could not open http://10.0.0.2:99/cast/audio/1?k=SECRETKEY now');
      final all = log.lines.join('\n');
      for (final bad in ['4711', 'TOKENTOKEN', 'SECRETKEY', 'SIGNED']) {
        expect(all, isNot(contains(bad)));
      }
      expect(all, contains('title="One"'));
      expect(all, contains('cloud.example'));
    });

    test('the position that is told all the time is kept only when play or pause changes', () {
      for (var i = 0; i < 50; i++) {
        log.message({'t': TvTo.castState, 'positionMs': i, 'playing': true}, out: true);
      }
      log.message({'t': TvTo.castState, 'positionMs': 60, 'playing': false}, out: true);
      expect(log.lines, hasLength(2));
    });

    test('only the newest lines are kept, a long one is cut, and the same one again is counted', () {
      for (var i = 0; i < TvLog.keep + 20; i++) {
        log.add('line $i');
      }
      expect(log.lines, hasLength(TvLog.keep));
      expect(log.lines.last, endsWith('line ${TvLog.keep + 19}'));
      log.add('x' * 5000);
      expect(log.lines.last.length, lessThan(400));
      log
        ..add('oops')
        ..add('oops')
        ..add('oops');
      expect(log.lines.last, endsWith('oops (×3)'));
    });
  });

  group('the file', () {
    late Directory dir;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('tvlog');
      TvLog.instance = TvLog();
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('has both sides; the newest twenty stay and other files are left alone', () async {
      TvLog.instance.add('from the phone');
      final file = TvLogFile(folder: '${dir.path}/Logs', version: () async => '9.9', access: const _Access(true));
      File('${dir.path}/Logs/mine.txt')
        ..createSync(recursive: true)
        ..writeAsStringSync('x');
      late String path;
      for (var i = 0; i < 23; i++) {
        path = await file.save({
          'name': 'Mi Box',
          'version': '1.2',
          'lines': ['from the TV', 5],
          'playback': ['youtube: the player is ready'],
        }, at: DateTime(2026, 12, 10, 8, 0, i));
      }
      final text = File(path).readAsStringSync();
      for (final has in ['This phone: 9.9', 'TV: Mi Box, 1.2', 'from the phone', 'from the TV', 'youtube: the player is ready']) {
        expect(text, contains(has));
      }
      final names = [for (final f in Directory('${dir.path}/Logs').listSync()) f.uri.pathSegments.last];
      expect(names, hasLength(21));
      expect(names, contains('mine.txt'));
      expect(names, contains('log_2026-12-10_080022.txt'));
      expect(names, isNot(contains('log_2026-12-10_080000.txt')));
    });

    test('saved on the TV itself (its party menu): it is the TV\'s, and says so', () async {
      TvLog.instance.add('the party started');
      TvLogFile.instance = TvLogFile(folder: '${dir.path}/Logs', version: () async => '9.9', access: const _Access(true));
      addTearDown(() => TvLogFile.instance = const TvLogFile());
      final said = await saveLogOnTv('Living room');
      expect(said.ok, isTrue);
      expect(said.message, startsWith('Saved on this TV: RemoteTunes/Logs/log_'));
      final file = Directory('${dir.path}/Logs').listSync().whereType<File>().single;
      final text = file.readAsStringSync();
      expect(text, contains('This TV (Living room): 9.9'));
      expect(text, contains('the party started'));
      expect(text, isNot(contains('none answered')));
      TvLogFile.instance = TvLogFile(folder: dir.path, version: () async => '9.9', access: const _Access(false));
      expect((await saveLogOnTv('Living room')).ok, isFalse);
    });

    test('without the right to write files it says so', () async {
      final file = TvLogFile(folder: dir.path, version: () async => '9.9', access: const _Access(false));
      await expectLater(file.save(null), throwsA(isA<FileSystemException>().having((e) => e.message, 'message', contains('All files access'))));
    });
  });

  group('over the line', () {
    late TvDisplayServer tv;
    late TvLink link;
    final kept = <Map<String, Object?>>[];

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      kept.clear();
      TvLog.instance = TvLog();
      TvLink.onLog = (m) async {
        kept.add(m);
        return (ok: true, message: 'Saved on the phone.');
      };
      tv = TvDisplayServer(
        engine: FakeKaraokeEngine(),
        store: SoundfontStore(folder: () async => throw UnimplementedError()),
        name: 'TV',
        newPin: () => '1234',
        log: TvLog(),
        logWait: const Duration(milliseconds: 300),
      );
      final port = await tv.start(port: 0);
      link = await TvLink.connect('127.0.0.1', port, phoneName: 'Phone', pin: '1234');
    });
    tearDown(() async {
      TvLink.onLog = null;
      await link.release();
      await tv.stop();
    });

    Future<void> until(bool Function() ok) async {
      for (var i = 0; i < 100 && !ok(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(ok(), isTrue);
    }

    test('Send log on the TV: the phone keeps it and the TV says so', () async {
      link.send(TvTo.kqueue, {'now': 'Boom Boom', 'next': <String>[]});
      await until(() => tv.log.lines.any((l) => l.contains('Boom Boom')));
      await tv.sendLog();
      await until(() => tv.display.logSaid == 'Saved on the phone.');
      expect(kept.single['name'], 'TV');
      expect((kept.single['lines'] as List).join(), contains('Boom Boom'));
      expect(TvLog.instance.lines.join(), contains('Boom Boom'), reason: 'and the phone remembers what it sent');
    });

    test('the phone asks for the log of the TV; nothing is saved twice', () async {
      expect(TvLink.open, contains(link));
      final m = await link.askLog();
      expect(m!['name'], 'TV');
      expect(kept, isEmpty);
    });

    test('a phone that cannot keep it, or does not know how, is told about on the TV', () async {
      TvLink.onLog = (m) async => throw const FileSystemException('no');
      await tv.sendLog();
      await until(() => tv.display.logSaid == 'The phone could not keep the log.');
      TvLink.onLog = (m) => Completer<({bool ok, String message})>().future;
      await tv.sendLog();
      await until(() => tv.display.logSaid?.contains('did not answer') ?? false);
    });

    test('with no phone there is nobody to send it to; the log outlives the phone', () async {
      await link.release();
      await until(() => tv.display.phone == null);
      expect(TvLink.open, isNot(contains(link)));
      await tv.sendLog();
      expect(tv.display.logSaid, 'No phone is connected.');
      expect(tv.log.lines, isNotEmpty);
    });
  });

  testWidgets('the TV home has Send log, reached with the remote, and shows what became of it', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final display = TvDisplay()..rows = [];
    var pressed = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ListenableBuilder(listenable: display, builder: (_, __) => TvHome(display: display, onAsk: (_, [__ = const {}]) {}, onLog: () => pressed++)))));
    await tester.tap(find.byKey(const Key('tv-send-log')));
    expect(pressed, 1);
    display.logSaid = 'Saved on the phone.';
    display.changed();
    await tester.pump();
    expect(find.byKey(const Key('tv-log-said')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
