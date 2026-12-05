/// The cast button of Now Playing: tap to send this phone's music to a TV (the sound plays there, the phone's speaker is silent and
/// its buttons go on working); tap again to bring it back.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../player/queue_aware_engine.dart';
import '../player/server/player_library.dart';
import 'cast_file_server.dart';
import 'tv_cast_controller.dart';
import 'tv_link.dart';
import 'tv_picker.dart';

class CastButton extends StatefulWidget {
  const CastButton({super.key, required this.engine, required this.library, this.connect = connectToTvLink});

  final QueueAwareEngine engine;
  final PlayerLibrary library;

  /// Finds a TV and connects (a test passes its own).
  final Future<TvLink?> Function(BuildContext context) connect;

  @override
  State<CastButton> createState() => _CastButtonState();
}

class _CastButtonState extends State<CastButton> {
  TvCastController? _cast;

  @override
  void dispose() {
    final c = _cast;
    if (c != null) unawaited(c.stop());
    super.dispose();
  }

  Future<void> _tap() async {
    final c = _cast;
    if (c != null) {
      setState(() => _cast = null);
      await c.stop();
      return;
    }
    final link = await widget.connect(context);
    if (link == null || !mounted) return;
    final cast = TvCastController(engine: widget.engine, server: CastFileServer(widget.library), link: link, library: widget.library);
    setState(() => _cast = cast);
    await cast.start();
    unawaited(cast.link.lost.then((_) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('The TV is not there any more. The music plays on this phone.')));
      setState(() => _cast = null);
    }));
  }

  @override
  Widget build(BuildContext context) {
    final on = _cast?.isOn ?? false;
    return IconButton(
      key: const Key('cast-music'),
      tooltip: on ? 'On ${_cast!.tv}: tap to play on this phone' : 'Play on a TV',
      icon: Icon(on ? Icons.cast_connected_rounded : Icons.cast_rounded, color: on ? Theme.of(context).colorScheme.primary : null),
      onPressed: _tap,
    );
  }
}
