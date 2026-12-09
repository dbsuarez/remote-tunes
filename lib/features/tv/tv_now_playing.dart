/// The TV's now-playing screen for music from the phone: the cover large over a blurred copy of itself, the song and the artist,
/// how far it is, round buttons for the remote, and pills for the words, the queue and a dim screen for the night. Drawn on the
/// 1920 x 1080 picture every TV screen is (see `tv_display_screen.dart`), in the colours of the skin the owner chose.
library;

import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../core/theme/skin.dart';
import 'tv_display_server.dart';
import 'tv_widgets.dart';

class TvNowPlaying extends StatefulWidget {
  const TvNowPlaying({super.key, required this.display, required this.onAsk, required this.lyrics, required this.hasWords, this.registerBack});

  final TvDisplay display;

  /// Asks the phone (see `TvFrom.ask`).
  final void Function(String what, [Map<String, Object?> more]) onAsk;

  /// The words, big (shown beside the song while the Lyrics pill is on).
  final WidgetBuilder lyrics;
  final bool hasWords;

  /// Tells the screen what the Back key should close first (a panel that is open); it returns true when it closed one.
  final void Function(bool Function()? closeFirst)? registerBack;

  @override
  State<TvNowPlaying> createState() => _TvNowPlayingState();
}

class _TvNowPlayingState extends State<TvNowPlaying> {
  bool _words = false;
  bool _queue = false;
  bool _dark = false;
  final _playFocus = FocusNode(debugLabel: 'tv-now-play');

  @override
  void initState() {
    super.initState();
    widget.registerBack?.call(_closeFirst);
    // The arrows start on play/pause (autofocus gives way to the key listener that already has the focus).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _playFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    widget.registerBack?.call(null);
    _playFocus.dispose();
    super.dispose();
  }

  bool _closeFirst() {
    if (_queue || _words || _dark) {
      setState(() => _queue = _words = _dark = false);
      return true;
    }
    return false;
  }

  static String _clock(int ms) {
    final s = ms ~/ 1000;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.display;
    final cast = d.cast!;
    final skin = d.skin;
    final showWords = _words && widget.hasWords;
    return Stack(
      key: const Key('tv-cast'),
      fit: StackFit.expand,
      children: [
        _Backdrop(art: cast.artUrl, skin: skin),
        Row(
          children: [
            Expanded(child: _Main(playFocus: _playFocus, display: d, skin: skin, onAsk: widget.onAsk, words: _words, queue: _queue, dark: _dark, onWords: () => setState(() => _words = !_words), onQueue: () => setState(() => _queue = !_queue), onDark: () => setState(() => _dark = !_dark), compact: showWords || _queue)),
            if (showWords) SizedBox(width: 900, child: widget.lyrics(context)),
            if (_queue) SizedBox(width: 640, child: _QueueCard(display: d, skin: skin, onAsk: widget.onAsk)),
          ],
        ),
        if (_dark) const Positioned.fill(child: IgnorePointer(child: ColoredBox(key: Key('tv-dim'), color: Color(0xCC000000)))),
      ],
    );
  }
}

/// The cover blurred and darkened to the skin's background, so the words and buttons read on it.
class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.art, required this.skin});

  final String? art;
  final Skin skin;

  @override
  Widget build(BuildContext context) => Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: skin.background),
          if (art != null)
            ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 48, sigmaY: 48),
              child: Image.network(art!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
            ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [skin.background.withValues(alpha: 0.45), skin.background.withValues(alpha: 0.95)]),
            ),
          ),
        ],
      );
}

class _Main extends StatelessWidget {
  const _Main({required this.playFocus, required this.display, required this.skin, required this.onAsk, required this.words, required this.queue, required this.dark, required this.onWords, required this.onQueue, required this.onDark, required this.compact});

  final FocusNode playFocus;
  final TvDisplay display;
  final Skin skin;
  final void Function(String what, [Map<String, Object?> more]) onAsk;
  final bool words, queue, dark, compact;
  final VoidCallback onWords, onQueue, onDark;

  @override
  Widget build(BuildContext context) {
    final cast = display.cast!;
    final ink = tvInk(skin);
    final art = compact ? 240.0 : 340.0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(72, 72, 48, 72),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(skin.cardRadius),
                child: SizedBox(
                  width: art,
                  height: art,
                  child: cast.artUrl == null
                      ? ColoredBox(color: skin.surfaceHigh, child: Icon(Icons.music_note_rounded, size: art / 2, color: ink.withValues(alpha: 0.6)))
                      : Image.network(cast.artUrl!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => ColoredBox(color: skin.surfaceHigh, child: Icon(Icons.music_note_rounded, size: art / 2, color: ink.withValues(alpha: 0.6)))),
                ),
              ),
              const SizedBox(width: 36),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(cast.title, key: const Key('tv-cast-title'), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink, fontSize: compact ? 44 : 60, fontWeight: FontWeight.w800, height: 1.1)),
                    const SizedBox(height: 10),
                    Text(cast.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink.withValues(alpha: 0.75), fontSize: compact ? 28 : 34)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 28),
          ValueListenableBuilder<int>(
            valueListenable: display.position,
            builder: (context, ms, _) {
              final total = cast.durationMs;
              return Row(
                children: [
                  SizedBox(width: 90, child: Text(_TvNowPlayingState._clock(ms), style: TextStyle(color: ink.withValues(alpha: 0.8), fontSize: 24))),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(value: total <= 0 ? null : (ms / total).clamp(0.0, 1.0), minHeight: 8, color: skin.primary, backgroundColor: ink.withValues(alpha: 0.25)),
                    ),
                  ),
                  SizedBox(width: 90, child: Text(total <= 0 ? '' : '-${_TvNowPlayingState._clock((total - ms).clamp(0, total))}', textAlign: TextAlign.end, style: TextStyle(color: ink.withValues(alpha: 0.8), fontSize: 24))),
                ],
              );
            },
          ),
          const SizedBox(height: 24),
          Wrap(
            spacing: 14,
            runSpacing: 14,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _Round(key: const Key('tv-previous'), skin: skin, icon: Icons.skip_previous_rounded, label: 'Previous', onPressed: () => onAsk('previous')),
              _Round(key: const Key('tv-play'), skin: skin, icon: display.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, label: display.playing ? 'Pause' : 'Play', big: true, focusNode: playFocus, onPressed: () => onAsk('toggle')),
              _Round(key: const Key('tv-next'), skin: skin, icon: Icons.skip_next_rounded, label: 'Next', onPressed: () => onAsk('next')),
              _Round(key: const Key('tv-shuffle'), skin: skin, icon: Icons.shuffle_rounded, label: 'Shuffle', onPressed: () => onAsk('shuffle')),
              _Round(key: const Key('tv-repeat'), skin: skin, icon: Icons.repeat_rounded, label: 'Repeat', onPressed: () => onAsk('repeat')),
              const SizedBox(width: 16),
              _Pill(key: const Key('tv-pill-words'), skin: skin, icon: Icons.lyrics_rounded, label: 'Lyrics', on: words, onPressed: onWords),
              _Pill(key: const Key('tv-pill-queue'), skin: skin, icon: Icons.queue_music_rounded, label: 'Queue', on: queue, onPressed: onQueue),
              _Pill(key: const Key('tv-pill-dark'), skin: skin, icon: Icons.nightlight_round, label: 'Dark mode', on: dark, onPressed: onDark),
            ],
          ),
        ],
      ),
    );
  }
}

class _Round extends StatelessWidget {
  const _Round({super.key, required this.skin, required this.icon, required this.label, required this.onPressed, this.big = false, this.focusNode});

  final Skin skin;
  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool big;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final size = big ? 104.0 : 80.0;
    return Tooltip(
      message: label,
      child: TvFocus(
        skin: skin,
        circle: true,
        focusNode: focusNode,
        onPressed: onPressed,
        builder: (_, __, ink) => SizedBox(width: size, height: size, child: Icon(icon, size: big ? 60 : 44, color: ink)),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({super.key, required this.skin, required this.icon, required this.label, required this.on, required this.onPressed});

  final Skin skin;
  final IconData icon;
  final String label;
  final bool on;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => TvFocus(
        skin: skin,
        radius: 40,
        onPressed: onPressed,
        builder: (_, focused, ink) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 30, color: !focused && on ? skin.primary : ink),
            const SizedBox(width: 10),
            Text(label, style: TextStyle(color: !focused && on ? skin.primary : ink, fontSize: 26, fontWeight: FontWeight.w700)),
          ],
        ),
      );
}

/// "Next in the queue": the songs that follow, each one a button that plays it.
class _QueueCard extends StatelessWidget {
  const _QueueCard({required this.display, required this.skin, required this.onAsk});

  final TvDisplay display;
  final Skin skin;
  final void Function(String what, [Map<String, Object?> more]) onAsk;

  @override
  Widget build(BuildContext context) {
    final ink = tvInk(skin);
    final items = display.queue;
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 48, 48, 48),
      child: DecoratedBox(
        key: const Key('tv-queue'),
        decoration: BoxDecoration(color: skin.surface.withValues(alpha: 0.94), borderRadius: BorderRadius.circular(skin.cardRadius + 12)),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(display.queueName, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink, fontSize: 36, fontWeight: FontWeight.w800)),
              const SizedBox(height: 18),
              Expanded(
                child: items.isEmpty
                    ? Text('Nothing is waiting.', style: TextStyle(color: ink.withValues(alpha: 0.7), fontSize: 28))
                    : ListView.separated(
                        itemCount: items.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 12),
                        itemBuilder: (context, i) {
                          final item = items[i];
                          return TvFocus(
                            key: Key('tv-queue-$i'),
                            skin: skin,
                            autofocus: i == 0,
                            padding: const EdgeInsets.all(10),
                            onPressed: () => onAsk('playItem', {'id': item.id}),
                            builder: (_, __, ink) => Row(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: SizedBox(
                                    width: 88,
                                    height: 88,
                                    child: item.artUrl == null
                                        ? ColoredBox(color: skin.surface, child: Icon(Icons.music_note_rounded, color: ink.withValues(alpha: 0.6), size: 40))
                                        : Image.network(item.artUrl!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => ColoredBox(color: skin.surface, child: Icon(Icons.music_note_rounded, color: ink.withValues(alpha: 0.6), size: 40))),
                                  ),
                                ),
                                const SizedBox(width: 20),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink, fontSize: 30, fontWeight: FontWeight.w700)),
                                      Text(item.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink.withValues(alpha: 0.75), fontSize: 24)),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
