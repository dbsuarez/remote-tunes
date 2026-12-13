import 'package:flutter/services.dart';

/// Android's "All files access": needed to write tags into music files in
/// shared folders (Android 11 and newer). Off by default; the user switches it on
/// in the phone's own settings page.
class FileAccess {
  const FileAccess();

  static const _channel = MethodChannel('remotetunes/update');

  /// True when the app may change any file (also true where the question does
  /// not apply, e.g. old Android or tests).
  Future<bool> canWriteAll() async {
    try {
      return await _channel.invokeMethod<bool>('canWriteAllFiles') ?? true;
    } catch (_) {
      return true;
    }
  }

  /// The room on the storage that holds [path]: free and total bytes (null when it cannot be told: not Android, a test).
  Future<({int free, int total})?> space([String path = '/storage/emulated/0']) async {
    try {
      final m = await _channel.invokeMapMethod<String, Object?>('freeSpace', {'path': path});
      final free = m?['free'], total = m?['total'];
      if (free is int && total is int) return (free: free, total: total);
    } catch (_) {}
    return null;
  }

  /// Opens the phone's page where the right is switched on.
  Future<void> openSettings() async {
    try {
      await _channel.invokeMethod<void>('openAllFilesSettings');
    } catch (_) {}
  }
}
