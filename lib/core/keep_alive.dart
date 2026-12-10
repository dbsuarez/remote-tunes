import 'package:flutter/services.dart';

/// Keeps the app running with the screen locked while another device depends on it (see
/// `KeepAliveService.kt`: a notification shows for as long). Each thing that needs it holds it under
/// its own name.
class KeepAlive {
  const KeepAlive();

  /// Told when Android refused (kept for Send log).
  static void Function(String where, Object error)? onProblem;

  static const _channel = MethodChannel('remotetunes/keepalive');

  Future<void> hold(String name, String text) => _call('hold', {'name': name, 'text': text});

  Future<void> release(String name) => _call('release', {'name': name});

  /// Android lets the app run with the screen locked as long as it needs (true also where the question does not apply).
  Future<bool> unrestricted() async {
    try {
      return await _channel.invokeMethod<bool>('unrestricted') ?? true;
    } catch (_) {
      return true;
    }
  }

  /// Shows Android's question that allows it.
  Future<void> askUnrestricted() async {
    try {
      await _channel.invokeMethod<void>('askUnrestricted');
    } catch (_) {}
  }

  Future<void> _call(String method, Map<String, Object?> arguments) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } on PlatformException catch (e) {
      onProblem?.call('keeping the app running', e);
      // Best effort: without it the link drops when the phone sleeps, nothing worse.
    } on MissingPluginException {
      // Not on Android (tests).
    }
  }
}

/// Does nothing (tests).
class NoKeepAlive extends KeepAlive {
  const NoKeepAlive();

  @override
  Future<void> hold(String name, String text) async {}
  @override
  Future<void> release(String name) async {}
}
