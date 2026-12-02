import 'dart:async';

import 'package:remote_tunes/features/ambience/ambience_fireflies.dart';

/// The fireflies on Ambience's own sounds move for ever, which would keep every `pumpAndSettle` waiting:
/// in tests they hold still, except in the test that asks for them to move.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  FireflyClock.motion = false;
  await testMain();
}
