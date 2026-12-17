import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/tv/tv_update_button.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:remote_tunes/data/database/app_database.dart';
import 'package:remote_tunes/features/update/update_controller.dart';
import 'package:remote_tunes/features/update/update_service.dart';
import 'package:remote_tunes/providers/providers.dart';

class _Updates extends UpdateController {
  _Updates(super.ref);
  int checks = 0;

  @override
  Future<void> check({bool quiet = false}) async {
    checks++;
    state = const UpdateState(status: UpdateStatus.upToDate);
  }
}

void main() {
  whatsNewTests();
  testWidgets('the remote is on the button from the start, and OK looks for an update', (tester) async {
    late _Updates updates;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        updateProvider.overrideWith((ref) => updates = _Updates(ref)),
        installedAppProvider.overrideWith((ref) async => const InstalledApp('1.0.80', 5, 'armeabi-v7a')),
      ],
      child: const MaterialApp(home: Scaffold(body: Center(child: TvUpdateButton()))),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Check for update'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(updates.checks, 1);
    expect(find.text('You have the newest version.'), findsOneWidget);
  });
}

class _Native implements UpdateNative {
  final calls = <String>[];
  @override
  Future<({String version, int build, String abi})?> info() async => (version: '1.0.148', build: 1, abi: 'armeabi-v7a');
  @override
  Future<bool> canInstall() async => true;
  @override
  Future<void> openInstallSettings() async => calls.add('settings');
  @override
  Future<void> install(String path) async => calls.add('install ${path.split(RegExp(r'[\\/]')).last}');
  @override
  Stream<InstallResult> get installResults => const Stream.empty();
  @override
  Stream<String> get installSteps => const Stream.empty();
}

String _rel(String v, String body) => jsonEncode({
      'tag_name': 'v$v',
      'body': body,
      'assets': [
        {
          'name': 'app-armeabi-v7a-release.apk',
          'browser_download_url': 'https://github.com/$kUpdateRepo/releases/download/v$v/app-armeabi-v7a-release.apk',
          'size': 5,
        },
      ],
    });

void whatsNewTests() {
  testWidgets("Install shows what's new since the installed version first; Not now installs nothing, Download installs, and a second press goes straight on", (tester) async {
    final dir = Directory.systemTemp.createTempSync('rt_tvupd_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final native = _Native();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWith((ref) {
          final db = AppDatabase.forTesting(NativeDatabase.memory());
          ref.onDispose(db.close);
          return db;
        }),
        updateNativeProvider.overrideWithValue(native),
        installedAppProvider.overrideWith((ref) async => const InstalledApp('1.0.148', 1, 'armeabi-v7a')),
        updateCheckerProvider.overrideWithValue(UpdateChecker(
            client: MockClient((r) async {
          if (r.url.host != 'api.github.com') return http.Response.bytes(utf8.encode('hello'), 200);
          if (r.url.path.endsWith('/latest')) return http.Response(_rel('1.0.151', '- Quieter marks'), 200);
          return http.Response('[${_rel('1.0.151', '- Quieter marks')},${_rel('1.0.150', '- **Updates** you can find')},${_rel('1.0.148', '- old')}]', 200);
        }))),
        updateDirProvider.overrideWithValue(() async => dir),
      ],
      child: const MaterialApp(home: Scaffold(body: Center(child: TvUpdateButton()))),
    ));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.select); // Check for update
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    expect(find.text('Install 1.0.151'), findsOneWidget);

    Future<void> press() async {
      await tester.runAsync(() async {
        await tester.sendKeyEvent(LogicalKeyboardKey.select);
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
    }

    await press();
    expect(find.byKey(const Key('update-notes')), findsOneWidget);
    expect(find.text('Version 1.0.151'), findsOneWidget);
    expect(find.text('Version 1.0.150'), findsOneWidget);
    expect(find.text('Version 1.0.148'), findsNothing, reason: 'the installed one is not new');
    expect(Focus.of(tester.element(find.text('Download and install'))).hasFocus, isTrue, reason: 'the remote starts on Download');
    // Left to Not now, OK: nothing is installed.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    await press();
    expect(find.byKey(const Key('update-notes')), findsNothing);
    expect(native.calls, isEmpty);

    await press(); // Install again: the dialog again, OK on Download
    expect(find.byKey(const Key('update-notes')), findsOneWidget);
    await press();
    expect(find.byKey(const Key('update-notes')), findsNothing);
    expect(native.calls, ['install RemoteTunes-1.0.151-armeabi-v7a.apk']);

    // Android's install screen closed without installing: back on the TV, Install goes straight to the install.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Install 1.0.151'), findsOneWidget);
    await press();
    expect(find.byKey(const Key('update-notes')), findsNothing, reason: 'already read for this version');
    expect(native.calls, ['install RemoteTunes-1.0.151-armeabi-v7a.apk', 'install RemoteTunes-1.0.151-armeabi-v7a.apk']);
  });
}
