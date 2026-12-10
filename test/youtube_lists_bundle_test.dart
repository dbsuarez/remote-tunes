import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/youtube/youtube_lists.dart';

/// A build made anywhere but on the owner's computer carries no lists. The failed look must not be remembered: the next one
/// would wait on it forever, and its error would be blamed on whoever looked first (it kept 1.0.98 to 1.0.100 from being built).
void main() {
  testWidgets('no lists in the build: every look says so', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMessageHandler('flutter/assets', (_) async => null);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMessageHandler('flutter/assets', null));

    final stray = <Object>[];
    Future<String?> look() {
      final done = Completer<String?>();
      runZonedGuarded(() async => done.complete(await bundledYtLists()), (e, _) => stray.add(e));
      return done.future.timeout(const Duration(seconds: 1), onTimeout: () => 'never answered');
    }

    final first = look();
    final second = look();
    await tester.pump(const Duration(seconds: 2));
    expect([await first, await second], [null, null]);
    expect(stray, isEmpty);
  });
}
