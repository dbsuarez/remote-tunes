import 'dart:io';

import 'package:flutter/material.dart' hide KeepAlive;
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:remote_tunes/core/keep_alive.dart';
import 'package:remote_tunes/core/screen_awake.dart';
import 'package:remote_tunes/features/share/share_nearby_screen.dart';
import 'package:remote_tunes/features/share/share_qr.dart';

void main() {
  late Directory root;
  List<String>? served;
  Map<String, Object?> Function()? listed;
  var stopped = 0;

  setUp(() {
    root = Directory.systemTemp.createTempSync('share_');
    File('${root.path}/DATA/songs.rtpack')
      ..createSync(recursive: true)
      ..writeAsBytesSync([1, 2, 3]);
    File('${root.path}/Logs/l.txt')
      ..createSync(recursive: true)
      ..writeAsStringSync('mine');
    ScreenAwake.setFlag = (_) async {};
    served = null;
    listed = null;
    stopped = 0;
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<void> open(WidgetTester tester, {List<String> addresses = const ['192.168.1.5']}) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => ShareNearbyScreen(
              root: root.path,
              name: 'Ana',
              addresses: () async => addresses,
              keepAlive: const _NoKeepAlive(),
              serve: (paths, list) async {
                served = paths;
                listed = list;
                return (port: 40123, key: 'k3y', stop: () async => stopped++);
              },
            ),
          )),
          child: const Text('go'),
        ),
      ),
    ));
    await tester.tap(find.text('go'));
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  testWidgets('it shows the QR and what is shared, serves only the shared files with their list, and stops when closed', (tester) async {
    await open(tester);
    expect(find.byKey(const Key('share-qr')), findsOneWidget);
    expect(find.text('192.168.1.5:40123'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('share-kind-DATA')), matching: find.textContaining('Songs')), findsOneWidget);
    expect(find.textContaining('Logs'), findsNothing);
    final qr = ShareQr.parse((tester.widget<QrImageView>(find.descendant(of: find.byKey(const Key('share-qr')), matching: find.byType(QrImageView))).key! as ValueKey<String>).value)!;
    expect((qr.base, qr.key, qr.name), ('http://192.168.1.5:40123', 'k3y', 'Ana'));
    expect(served, ['${root.path}/DATA/songs.rtpack']);
    expect(listed!(), {
      'name': 'Ana',
      'files': [
        [0, 'DATA/songs.rtpack', 3, File('${root.path}/DATA/songs.rtpack').statSync().modified.millisecondsSinceEpoch],
      ],
    });
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(stopped, 1);
  });

  testWidgets('with no Wi-Fi or hotspot it says so, shows no QR and serves nothing', (tester) async {
    await open(tester, addresses: const []);
    expect(find.byKey(const Key('share-qr')), findsNothing);
    expect(find.textContaining('Connect to Wi-Fi'), findsOneWidget);
    expect(served, isNull);
  });
}

class _NoKeepAlive extends KeepAlive {
  const _NoKeepAlive();
  @override
  Future<void> hold(String name, String text) async {}
  @override
  Future<void> release(String name) async {}
}
