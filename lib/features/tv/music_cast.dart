/// Sending the music to a TV: the sound plays there, this phone's speaker is silent and its buttons go on
/// working. Kept apart from Now Playing's buttons, so it goes on when they are not on screen.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../music/cast_control.dart';
import '../player/queue_aware_engine.dart';
import '../player/server/player_library.dart';
import 'cast_file_server.dart';
import 'tv_cast_controller.dart';
import 'tv_link.dart';
import 'tv_picker.dart';

class MusicCast extends ChangeNotifier implements CastControl {
  MusicCast({required this.engine, required this.library, this.connect = connectToTvLink});

  final QueueAwareEngine engine;
  final PlayerLibrary library;

  /// Finds a TV and connects (a test passes its own).
  final Future<TvLink?> Function(BuildContext context) connect;

  TvCastController? _cast;
  bool _gone = false;

  @override
  String? get tv => _cast?.tv;

  @override
  Future<void> toggle(BuildContext context) async {
    final running = _cast;
    if (running != null) {
      _cast = null;
      notifyListeners();
      await running.stop();
      return;
    }
    // Taken now: the button that was pressed may be gone by the time the TV is.
    final messenger = ScaffoldMessenger.maybeOf(context);
    final link = await connect(context);
    if (link == null || _gone) return;
    final cast = TvCastController(engine: engine, server: CastFileServer(library), link: link, library: library);
    _cast = cast;
    notifyListeners();
    await cast.start();
    unawaited(cast.link.lost.then((_) {
      if (_gone || _cast != cast) return;
      messenger?.showSnackBar(const SnackBar(content: Text('The TV is not there any more. The music plays on this phone.')));
      _cast = null;
      notifyListeners();
    }));
  }

  @override
  void dispose() {
    _gone = true;
    final running = _cast;
    _cast = null;
    if (running != null) unawaited(running.stop());
    super.dispose();
  }
}
