import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/core/widgets/empty_state.dart';

void main() {
  tearDown(() => EmptyStateAnimation.motion = false);

  Future<void> show(WidgetTester tester, {bool still = false}) => tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: still),
          child: const Scaffold(body: Center(child: EmptyStateAnimation(message: 'Nothing here.'))),
        ),
      ));

  testWidgets('shows its words and a small animation', (tester) async {
    await show(tester);
    expect(find.text('Nothing here.'), findsOneWidget);
    expect(find.byKey(const Key('empty-animation')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('moves while it is shown, and holds still when the phone asks for no animation', (tester) async {
    EmptyStateAnimation.motion = true;
    await show(tester);
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.binding.hasScheduledFrame, isTrue, reason: 'it keeps asking for frames');
    await show(tester, still: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'still: nothing asked for');
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });

  testWidgets('the compact one fits a small space', (tester) async {
    tester.view.physicalSize = const Size(300, 300);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: Center(child: EmptyStateAnimation(message: 'Nothing is switched on. Tap a sound on another page to add it here.', compact: true))),
    ));
    expect(tester.takeException(), isNull);
  });

  testWidgets('it can carry the one thing to do about it', (tester) async {
    var tapped = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Center(child: EmptyStateAnimation(message: 'No songs yet.', action: (label: 'Add a folder', icon: Icons.add, onPressed: () => tapped++)))),
    ));
    await tester.tap(find.byKey(const Key('empty-action')));
    expect(tapped, 1);
    expect(find.text('Add a folder'), findsOneWidget);
    expect(tester.getSize(find.byKey(const Key('empty-action'))).height, greaterThanOrEqualTo(40));
  });
}
