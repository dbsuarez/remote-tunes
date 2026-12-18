import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart' hide KeepAlive;
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/core/keep_alive.dart';
import 'package:remote_tunes/core/screen_awake.dart';
import 'package:remote_tunes/features/share/get_nearby_screen.dart';
import 'package:remote_tunes/features/share/nearby_get.dart';
import 'package:remote_tunes/features/share/share_files.dart';
import 'package:remote_tunes/features/share/share_qr.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory mine;
  const qr = ShareQr(base: 'http://1.2.3.4:5', key: 'k', name: 'Ana');
  ShareList? theirs;
  List<String>? copied;
  ({int free, int total})? room;
  bool? result;

  ShareList listOf(List<ShareFile> files) => (name: 'Ana', files: files, numbers: {for (var i = 0; i < files.length; i++) files[i].rel: i});

  setUp(() {
    mine = Directory.systemTemp.createTempSync('mine_');
    ScreenAwake.setFlag = (_) async {};
    SharedPreferences.setMockInitialValues({});
    theirs = listOf([
      (rel: 'DATA/songs.rtpack', size: 611000000, modified: 1000),
      (rel: 'DATA/songs.rtidx', size: 1000, modified: 1000),
      (rel: 'BGV/a.mp4', size: 5000000, modified: 1000),
    ]);
    copied = null;
    room = (free: 10000000000, total: 20000000000);
    result = null;
  });
  tearDown(() => mine.deleteSync(recursive: true));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => result = await showGetNearby(
            context,
            root: mine.path,
            scan: (_) async => qr,
            fetch: (_) async => theirs,
            room: () async => room,
            canWrite: () async => true,
            keepAlive: const _NoKeepAlive(),
            copy: (q, list, todo, onProgress) {
              copied = [for (final f in todo) f.rel];
              return (run: Future.value((ok: todo.length, failed: 0)), stop: () {});
            },
          ),
          child: const Text('go'),
        ),
      ),
    ));
    await tester.tap(find.text('go'));
    await settle(tester);
    await tester.tap(find.byKey(const Key('get-scan')));
    await settle(tester);
  }

  testWidgets('the kinds with what is to get; videos not ticked; Get them copies the ticked ones, the pack list last', (tester) async {
    await open(tester);
    expect(find.descendant(of: find.byKey(const Key('get-kind-DATA')), matching: find.textContaining('611 MB')), findsOneWidget);
    expect(tester.widget<CheckboxListTile>(find.byKey(const Key('get-kind-DATA'))).value, isTrue);
    expect(tester.widget<CheckboxListTile>(find.byKey(const Key('get-kind-BGV'))).value, isFalse);
    await tester.tap(find.byKey(const Key('get-them')));
    await settle(tester);
    expect(copied, ['DATA/songs.rtpack', 'DATA/songs.rtidx']);
    expect(find.textContaining('All copied: 2 files'), findsOneWidget);
    await tester.tap(find.byKey(const Key('get-done')));
    await settle(tester);
    expect(result, isTrue);
  });

  testWidgets('Back during a copy keeps the progress card; the screen shows the result after', (tester) async {
    final done = Completer<({int ok, int failed})>();
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => result = await showGetNearby(
            context,
            root: mine.path,
            scan: (_) async => qr,
            fetch: (_) async => theirs,
            room: () async => room,
            canWrite: () async => true,
            keepAlive: const _NoKeepAlive(),
            copy: (q, list, todo, onProgress) => (run: done.future, stop: () {}),
          ),
          child: const Text('go'),
        ),
      ),
    ));
    await tester.tap(find.text('go'));
    await settle(tester);
    await tester.tap(find.byKey(const Key('get-scan')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('get-them')));
    await settle(tester);
    expect(find.byKey(const Key('get-copying')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.byKey(const Key('get-copying')), findsOneWidget, reason: 'Back does not close the card while it copies');
    done.complete((ok: 2, failed: 0));
    await settle(tester);
    expect(find.byKey(const Key('get-copying')), findsNothing);
    expect(find.textContaining('All copied: 2 files'), findsOneWidget);
    expect(result, isNull, reason: 'still on the screen');
  });

  testWidgets('what is here already: Up to date; nothing at all to get says so', (tester) async {
    for (final f in theirs!.files) {
      File('${mine.path}/${f.rel}')
        ..createSync(recursive: true)
        ..writeAsBytesSync(List.filled(f.rel.endsWith('mp4') ? 1 : 1, 0));
    }
    theirs = listOf([for (final f in shareFilesUnder(mine.path).values) f]);
    await open(tester);
    expect(find.text('Everything is up to date.'), findsOneWidget);
    expect(find.byKey(const Key('get-them')), findsNothing);
  });

  testWidgets('not enough room: it says how much more is needed and copies nothing', (tester) async {
    room = (free: 100000000, total: 200000000);
    await open(tester);
    await tester.tap(find.byKey(const Key('get-them')));
    await settle(tester);
    expect(find.textContaining('Not enough room'), findsOneWidget);
    expect(copied, isNull);
  });

  testWidgets('the other phone gone: it says what to check', (tester) async {
    theirs = null;
    await open(tester);
    expect(find.textContaining('The other phone is not there any more'), findsOneWidget);
  });
}

class _NoKeepAlive extends KeepAlive {
  const _NoKeepAlive();
  @override
  Future<void> hold(String name, String text) async {}
  @override
  Future<void> release(String name) async {}
}
