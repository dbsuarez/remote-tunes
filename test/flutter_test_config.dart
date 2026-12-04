import 'dart:async';

import 'package:remote_tunes/core/widgets/empty_state.dart';
import 'package:remote_tunes/features/ambience/ambience_fireflies.dart';
import 'package:remote_tunes/features/music/landscape_player.dart';

/// The fireflies on Ambience's own sounds move for ever, which would keep every `pumpAndSettle` waiting:
/// in tests they hold still, except in the test that asks for them to move.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  FireflyClock.motion = false;
  EmptyStateAnimation.motion = false;
  // No accelerometer in a test: the phone is never turned.
  TiltWatcher.sensor = () => const Stream.empty();
  await testMain();
}
