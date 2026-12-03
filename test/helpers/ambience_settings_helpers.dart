import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Opens Ambience's menu and its Settings window.
Future<void> openAmbienceSettings(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('amb-menu')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('amb-settings')));
  await tester.pumpAndSettle();
}

/// Opens the Settings window and taps the setting with [key] (scrolled into view first).
Future<void> inAmbienceSettings(WidgetTester tester, String key) async {
  await openAmbienceSettings(tester);
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

/// Leaves the Settings window (it stays open after a setting that only opens a dialog).
Future<void> backFromAmbienceSettings(WidgetTester tester) async {
  await tester.pageBack();
  await tester.pumpAndSettle();
}
