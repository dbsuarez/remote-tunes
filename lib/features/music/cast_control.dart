import 'package:flutter/widgets.dart';

/// Sending this phone's music to a TV, as Now Playing sees it (the work is in features/tv, which the web app
/// does not reach). It tells its listeners when it starts and stops.
abstract class CastControl implements Listenable {
  /// The TV playing the music (null: the music is on this phone).
  String? get tv;

  /// Finds a TV and sends the music there, or brings it back.
  Future<void> toggle(BuildContext context);
}
