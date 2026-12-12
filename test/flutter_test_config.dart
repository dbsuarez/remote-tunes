import 'dart:async';
import 'dart:io';
import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/core/widgets/empty_state.dart';
import 'package:remote_tunes/features/ambience/ambience_fireflies.dart';
import 'package:remote_tunes/features/music/landscape_player.dart';

/// The fireflies on Ambience's own sounds move for ever, which would keep every `pumpAndSettle` waiting:
/// in tests they hold still, except in the test that asks for them to move.
///
/// `RT_TEST_SIZE=892x412` (logical pixels) runs every test on a screen of that size unless the test sets its own: a sweep
/// of the whole suite for what does not fit sideways. Not used in normal runs.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  FireflyClock.motion = false;
  EmptyStateAnimation.motion = false;
  // No accelerometer in a test: the phone is never turned.
  TiltWatcher.sensor = () => const Stream.empty();
  final size = _sweepSize();
  if (size != null) {
    setUp(() {
      final view = TestWidgetsFlutterBinding.ensureInitialized().platformDispatcher.implicitView!;
      view.physicalSize = size * view.devicePixelRatio;
    });
  }
  await testMain();
}

Size? _sweepSize() {
  final m = RegExp(r'^(\d+)x(\d+)$').firstMatch(Platform.environment['RT_TEST_SIZE'] ?? '');
  return m == null ? null : Size(double.parse(m.group(1)!), double.parse(m.group(2)!));
}
