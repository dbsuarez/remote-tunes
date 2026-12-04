import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:remote_tunes/features/update/changelog.dart';
import 'package:remote_tunes/features/update/changelog_screen.dart';
import 'package:remote_tunes/features/update/update_controller.dart';
import 'package:remote_tunes/features/update/update_service.dart';

void main() {
  test('the changelog is read into versions with their lines', () {
    final r = parseChangelog('''
# What's new

Some words before.

## 1.0.2 — Second
- **Bold** thing
- another

## 1.0.1 — First
- one
''');
    expect(r.map((e) => e.version), ['1.0.2', '1.0.1']);
    expect(r.first.title, 'Second');
    expect(r.first.notes, '- **Bold** thing\n- another');
    expect(r.last.notes, '- one');
  });

  test('the real file in the app has the newest versions, each with something to read', () {
    // The file is a plain asset: read from disk here.
    final text = parseChangelog(File('assets/changelog.md').readAsStringSync());
    expect(text, isNotEmpty);
    expect(text.first.version, matches(RegExp(r'^\d+\.\d+\.\d+$')));
    for (final e in text) {
      expect(e.notes.trim(), isNotEmpty, reason: 'version ${e.version} has no notes');
      expect(e.notes, isNot(contains('github.com')), reason: 'plain words, no links');
    }
  });

  test("GitHub's own notes lose the lines that are only links", () {
    expect(cleanReleaseNotes("## What's Changed\n\n**Full Changelog**: https://github.com/a/b/compare/v1...v2\n"), isEmpty);
    expect(cleanReleaseNotes("## What's Changed\n* Fix the thing by @someone\n\nFull Changelog: https://x"), '* Fix the thing by @someone');
    expect(cleanReleaseNotes('https://github.com/a/b/compare/v1...v2'), isEmpty);
  });

  group('the What\'s new screen', () {
    Future<void> open(WidgetTester tester, http.Response Function(http.Request) answer) async {
      // The asset is read again for each test (a read kept from the one before belongs to that test's clock and never answers).
      rootBundle.evict('assets/changelog.md');
      tester.view.physicalSize = const Size(500, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [updateCheckerProvider.overrideWithValue(UpdateChecker(repo: 'o/r', client: MockClient((r) async => answer(r))))],
        child: const MaterialApp(home: ChangelogScreen()),
      ));
      // The notes are read from the app's files and, best effort, asked of GitHub: wait until the list is there.
      for (var i = 0; i < 60 && find.byType(ListView).evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    testWidgets('the changes are listed here, with no internet at all', (tester) async {
      await open(tester, (_) => throw Exception('offline'));
      expect(find.textContaining('Version 1.0.'), findsWidgets);
      expect(find.textContaining('What\'s new', findRichText: true), findsWidgets);
      expect(find.textContaining('github', findRichText: true), findsNothing);
      expect(find.byType(Text), findsWidgets);
    });

    testWidgets('a version that is out but not in this app is added on top, with its notes cleaned', (tester) async {
      await open(
        tester,
        (r) => http.Response(
            jsonEncode([
              {
                'tag_name': 'v9.9.9',
                'name': 'RemoteTunes 9.9.9',
                'body': ['* A new thing', '', '**Full Changelog**: https://github.com/o/r/compare/a...b'].join(String.fromCharCode(10)),
                'published_at': '2027-01-01T00:00:00Z',
              },
            ]),
            200),
      );
      expect(find.text('Version 9.9.9'), findsOneWidget);
      expect(find.textContaining('A new thing', findRichText: true), findsOneWidget);
      expect(find.textContaining('Full Changelog', findRichText: true), findsNothing);
    });
  });
}
