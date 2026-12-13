import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/core/file_access.dart';
import 'package:remote_tunes/core/keep_alive.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';
import 'package:remote_tunes/features/tv/tv_display_server.dart';
import 'package:remote_tunes/features/tv/tv_link.dart';
import 'package:remote_tunes/features/tv/tv_log.dart';
import 'package:remote_tunes/features/tv/tv_logs_collect.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../karaoke/karaoke_session_test.dart' show FakeKaraokeEngine;

class _Writes extends FileAccess {
  const _Writes();
  @override
  Future<bool> canWriteAll() async => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  late String onTv, onPhone;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('tvlogs');
    onTv = '${tmp.path}/tv'.replaceAll('\\', '/');
    onPhone = '${tmp.path}/phone'.replaceAll('\\', '/');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  test('the logs the TV saved come to the phone once, in a folder for that TV; other files stay on the TV', () async {
    SharedPreferences.setMockInitialValues({});
    TvLink.keepAlive = const NoKeepAlive();
    for (final (name, text) in [('log_2026-12-13_210405.txt', 'the music stopped'), ('log_2026-12-12_080000.txt', 'older'), ('notes.txt', 'not a log')]) {
      File('$onTv/$name')
        ..createSync(recursive: true)
        ..writeAsStringSync(text);
    }
    final server = TvDisplayServer(
      engine: FakeKaraokeEngine()..tick = 0,
      store: SoundfontStore(folder: () async => throw UnimplementedError()),
      name: 'Living room',
      newPin: () => '1234',
      wrongWait: Duration.zero,
      logFolder: onTv,
      log: TvLog(),
    );
    final port = await server.start(port: 0);
    final link = await TvLink.connect('127.0.0.1', port, phoneName: 'Phone', pin: '1234');
    addTearDown(() async {
      await link.release();
      await server.stop();
    });

    expect(await collectTvLogs(link, messenger: null, read: (_) {}, root: onPhone, access: const _Writes()), 2);
    final folder = tvLogsFolder('Living room', root: onPhone);
    expect(File('$folder/log_2026-12-13_210405.txt').readAsStringSync(), 'the music stopped');
    expect(File('$folder/notes.txt').existsSync(), isFalse);
    expect(await collectTvLogs(link, messenger: null, read: (_) {}, root: onPhone, access: const _Writes()), 0, reason: 'only what the phone has not got');
  });

  test('a TV name becomes a folder name that can be made', () {
    expect(tvLogsFolder('Living/room: TV?', root: '/r'), '/r/TV Living room  TV');
    expect(tvLogsFolder('', root: '/r'), '/r/TV unnamed');
  });

  testWidgets('the logs are listed newest first, and one can be read', (t) async {
    final folder = '${tmp.path}/logs'.replaceAll('\\', '/');
    for (final (name, text) in [('log_2026-12-12_080000.txt', 'older'), ('log_2026-12-13_210405.txt', 'the music stopped')]) {
      File('$folder/$name')
        ..createSync(recursive: true)
        ..writeAsStringSync(text);
    }
    await t.pumpWidget(MaterialApp(home: TvLogsScreen(folder: folder, tv: 'Living room')));
    expect(find.text('13 Dec 2026, 21:04:05'), findsOneWidget);
    expect(t.getTopLeft(find.text('13 Dec 2026, 21:04:05')).dy, lessThan(t.getTopLeft(find.text('12 Dec 2026, 08:00:00')).dy));
    await t.tap(find.text('13 Dec 2026, 21:04:05'));
    await t.pumpAndSettle();
    expect(find.text('the music stopped'), findsOneWidget);
  });
}
