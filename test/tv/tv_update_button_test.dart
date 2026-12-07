import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/tv/tv_update_button.dart';
import 'package:remote_tunes/features/update/update_controller.dart';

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
