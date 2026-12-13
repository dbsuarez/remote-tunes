import 'package:flutter/services.dart';

/// The home-screen player on Android (PlayerWidget.kt): told what plays, it shows it with previous, play or pause, and next.
class HomeWidget {
  static const _channel = MethodChannel('remotetunes/widget');

  static String? _last;

  /// Shows [title] by [artist] (empty: nothing plays), playing or paused, with the cover at [art] (a file) if there is one. The
  /// same again is not sent.
  static Future<void> show({required String title, required String artist, required bool playing, String? art}) async {
    final key = '$title|$artist|$playing|$art';
    if (key == _last) return;
    _last = key;
    try {
      await _channel.invokeMethod<void>('show', {'title': title, 'artist': artist, 'playing': playing, 'art': ?art});
    } catch (_) {
      // Not Android, or a test.
    }
  }
}
