/// A Tube-oke list on the TV: the YouTube player fills the screen (the TV runs it itself; the phone only sent the video ids), and a bar
/// with the title and the buttons of the remote shows when a key is pressed, then hides again.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/skin.dart';
import '../../core/widgets/playback_widgets.dart' show formatDuration;
import '../youtube/youtube_player.dart';
import 'tv_models.dart';
import 'tv_widgets.dart';

class TvYoutube extends StatefulWidget {
  const TvYoutube({super.key, required this.yt, required this.skin, required this.onStop, this.makePlayer, this.registerBack, this.onNote, this.onEvent, this.pauses, this.volumes});

  /// Told all the player says, and what asks it to wait (true) or go on: for a party's video.
  final void Function(YtEvent e)? onEvent;
  final Stream<bool>? pauses;

  /// How loud a party's video plays (quiet hours), from now on.
  final Stream<double>? volumes;

  /// Told what happens, for the log.
  final void Function(String what)? onNote;

  final TvYt yt;
  final Skin skin;

  /// The person ended it (Stop, or Back with the bar hidden).
  final VoidCallback onStop;

  /// A test passes its own player.
  final YtPlayer Function()? makePlayer;
  final void Function(bool Function()? closeFirst)? registerBack;

  @override
  State<TvYoutube> createState() => _TvYoutubeState();
}

class _TvYoutubeState extends State<TvYoutube> {
  late final YtPlayer _player;
  StreamSubscription<YtEvent>? _sub;
  StreamSubscription<bool>? _pauses;
  StreamSubscription<double>? _volumes;
  late double _volume = widget.yt.volume;
  bool _volumeTold = false;
  final _focus = FocusNode(debugLabel: 'tv-yt', skipTraversal: true); // only listens: the arrows must not land on it
  final _playFocus = FocusNode(debugLabel: 'tv-yt-play');
  Timer? _hide;
  bool _bar = false;
  String _title = '';
  String _author = '';
  bool _playing = true;
  int _position = 0;
  int _duration = 0;
  int _index = 0;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _player = widget.makePlayer?.call() ?? WebViewYtPlayer();
    _sub = _player.events.listen(_heard);
    _pauses = widget.pauses?.listen((on) => unawaited(on ? _player.pause() : _player.play()));
    _volumes = widget.volumes?.listen((v) {
      _volume = v;
      unawaited(_player.setVolume(v));
    });
    widget.registerBack?.call(_closeBar);
    unawaited(_player.load(YtRequest(videos: widget.yt.ids, start: widget.yt.start, at: widget.yt.at, paused: widget.yt.paused)));
    _showBar();
  }

  @override
  void dispose() {
    widget.registerBack?.call(null);
    _hide?.cancel();
    _sub?.cancel();
    _pauses?.cancel();
    _volumes?.cancel();
    _focus.dispose();
    _playFocus.dispose();
    _player.dispose();
    super.dispose();
  }

  void _heard(YtEvent e) {
    if (!mounted) return;
    widget.onEvent?.call(e);
    if (e.problem != null) widget.onNote?.call('youtube: ${e.problem}');
    // The player forgets the volume while a video is got ready: it is told again once it plays.
    if (e.isPlaying == true && (!_playing || !_volumeTold) && _volume < 1) {
      _volumeTold = true;
      unawaited(_player.setVolume(_volume));
    }
    if (e.title != null && e.title!.isNotEmpty && e.title != _title) widget.onNote?.call('youtube: video ${(e.index ?? _index) + 1}, "${e.title}"');
    setState(() {
      _title = e.title ?? _title;
      _author = e.author ?? _author;
      _playing = e.isPlaying ?? _playing;
      _position = e.position ?? _position;
      _duration = e.duration ?? _duration;
      _index = e.index ?? _index;
      _problem = e.problem ?? (e.title != null ? null : _problem);
    });
  }

  void _showBar() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 7), () {
      if (mounted) _closeBar();
    });
    if (!_bar) {
      setState(() => _bar = true);
      // The ring starts on play/pause, once the bar can take the focus.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _bar) _playFocus.requestFocus();
      });
    }
  }

  bool _closeBar() {
    _hide?.cancel();
    if (!_bar) return false;
    setState(() => _bar = false);
    _focus.requestFocus();
    return true;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final k = event.logicalKey;
    if (k == LogicalKeyboardKey.mediaPlayPause) {
      _toggle();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.mediaTrackNext) {
      _next();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.mediaTrackPrevious) {
      unawaited(_player.previous());
      return KeyEventResult.handled;
    }
    if (!_bar && (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight || k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowDown || k == LogicalKeyboardKey.select || k == LogicalKeyboardKey.enter)) {
      _showBar();
      return KeyEventResult.handled;
    }
    if (_bar) _showBar();
    return KeyEventResult.ignored;
  }

  // A party's next song is in the phone's queue, not in this list of one.
  void _next() => widget.yt.party ? widget.onStop() : unawaited(_player.next());

  void _toggle() {
    unawaited(_playing ? _player.pause() : _player.play());
    setState(() => _playing = !_playing);
  }

  @override
  Widget build(BuildContext context) {
    final skin = widget.skin;
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Stack(
        key: const Key('tv-yt'),
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Colors.black),
          // The picture is YouTube's: the remote works on the bar, never on the web page.
          ExcludeFocus(child: IgnorePointer(child: _player.view)),
          if (_problem != null)
            Align(alignment: Alignment.topCenter, child: Padding(padding: const EdgeInsets.all(24), child: Chip(label: Text(_problem!, maxLines: 4, key: const Key('tv-yt-problem'), style: const TextStyle(fontSize: 22))))),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: AnimatedSlide(
              duration: const Duration(milliseconds: 200),
              offset: _bar ? Offset.zero : const Offset(0, 1.3),
              child: ExcludeFocus(excluding: !_bar, child: _bar_(skin)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bar_(Skin skin) {
    final ink = Colors.white;
    return Container(
      key: const Key('tv-yt-bar'),
      padding: const EdgeInsets.fromLTRB(72, 40, 72, 48),
      decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0xEE000000), Colors.transparent])),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_title.isEmpty ? widget.yt.name : _title, key: const Key('tv-yt-title'), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink, fontSize: 44, fontWeight: FontWeight.w800)),
          Text(_author.isEmpty ? '${widget.yt.name} · ${_index + 1} of ${widget.yt.ids.length}' : '$_author · ${widget.yt.name}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink.withValues(alpha: 0.75), fontSize: 28)),
          const SizedBox(height: 14),
          Row(children: [
            Text(formatDuration(_position), style: TextStyle(color: ink, fontSize: 24)),
            const SizedBox(width: 16),
            Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: _duration <= 0 ? null : (_position / _duration).clamp(0.0, 1.0), minHeight: 8, color: skin.primary, backgroundColor: Colors.white24))),
            const SizedBox(width: 16),
            Text(_duration <= 0 ? '' : formatDuration(_duration), style: TextStyle(color: ink, fontSize: 24)),
          ]),
          const SizedBox(height: 18),
          Row(
            children: [
              _btn(skin, const Key('tv-yt-previous'), Icons.skip_previous_rounded, 'Previous', () => _player.previous()),
              _btn(skin, const Key('tv-yt-back10'), Icons.replay_10_rounded, 'Back 10 s', () => _player.seek((_position - 10).clamp(0, _duration > 0 ? _duration : 1 << 30))),
              _btn(skin, const Key('tv-yt-play'), _playing ? Icons.pause_rounded : Icons.play_arrow_rounded, _playing ? 'Pause' : 'Play', _toggle, focusNode: _playFocus, big: true),
              _btn(skin, const Key('tv-yt-forward10'), Icons.forward_10_rounded, 'Forward 10 s', () => _player.seek(_position + 10)),
              _btn(skin, const Key('tv-yt-next'), Icons.skip_next_rounded, 'Next', _next),
              const SizedBox(width: 24),
              _btn(skin, const Key('tv-yt-stop'), Icons.stop_rounded, 'Stop', widget.onStop),
            ],
          ),
        ],
      ),
    );
  }

  Widget _btn(Skin skin, Key key, IconData icon, String label, VoidCallback onPressed, {FocusNode? focusNode, bool big = false}) => Padding(
        padding: const EdgeInsets.only(right: 14),
        child: Tooltip(
          message: label,
          child: TvFocus(
            key: key,
            skin: skin,
            circle: true,
            focusNode: focusNode,
            onPressed: onPressed,
            builder: (_, __, ink) => SizedBox(width: big ? 96 : 76, height: big ? 96 : 76, child: Icon(icon, size: big ? 56 : 42, color: ink)),
          ),
        ),
      );
}

/// For tests: the TV's Tube-oke screen with a player of their own.
class TvYoutubeForTest extends StatelessWidget {
  const TvYoutubeForTest({super.key, required this.player, required this.onStop});

  final YtPlayer player;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) => TvYoutube(yt: const TvYt(name: 'Dantes list', ids: ['aaaaaaaaaaa', 'bbbbbbbbbbb']), skin: Skin.remoteTunes, onStop: onStop, makePlayer: () => player);
}
