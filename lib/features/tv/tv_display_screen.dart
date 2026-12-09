/// The TV screen: a waiting page with the four digits, then the words of the song very large. The TV's remote does everything on
/// it (see docs/26_TV_MODE.md): any arrow brings the control bar, the arrows move along it, OK presses, the media keys always work,
/// Back hides the bar, then goes to the waiting page, then leaves.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/network_addresses.dart';
import '../../core/screen_awake.dart';
import '../karaoke/karaoke_engine.dart';
import '../karaoke/lyric_stage.dart';
import '../karaoke/soundfont_store.dart';
import '../karaoke/stage_backdrop.dart';
import '../player/server/player_advertiser.dart';
import 'cast_player.dart';
import 'tv_display_server.dart';
import 'tv_protocol.dart';

/// How far the arrows and the fast keys move the song.
const tvSkipSeconds = 10.0;

/// How much of the TV's width and height the picture uses (the rest is a margin, so a TV that cuts its edges loses nothing).
const _tvSafe = 0.95;

class TvDisplayScreen extends StatefulWidget {
  const TvDisplayScreen({super.key, this.server, this.name = 'RemoteTunes TV', this.exitable = true, this.update});

  /// On the waiting page of a real television: the button that updates the app.
  final Widget? update;

  /// The TV's server (a test passes its own, already made); by default one is made and told to the network.
  final TvDisplayServer? server;

  /// What phones show for this TV.
  final String name;

  /// Back from the waiting page leaves (on a phone that tries the screen). On a TV it is the end of the app anyway.
  final bool exitable;

  @override
  State<TvDisplayScreen> createState() => _TvDisplayScreenState();
}

class _TvDisplayScreenState extends State<TvDisplayScreen> with StageBackdropHolder {
  late final TvDisplayServer _server;
  final _keys = FocusNode(debugLabel: 'tv-keys');
  final _playFocus = FocusNode(debugLabel: 'tv-play');
  final _awake = Completer<void>();
  bool _ownsServer = false;
  bool _bar = false;
  Timer? _hide;
  List<StageLine> _lines = const [];
  Object? _linesFor;
  Object? _castLinesFor;
  List<StageLine> _castStage = const [];
  final _tokens = <String>{};
  static const _tokensKey = 'tv_tokens';
  PlayerAdvertiser? _advertiser;

  TvDisplay get _display => _server.display;

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    unawaited(ScreenAwake.during(() => _awake.future));
    final given = widget.server;
    if (given != null) {
      _server = given;
    } else {
      _ownsServer = true;
      _advertiser = BonsoirPlayerAdvertiser(type: tvServiceType);
      _server = TvDisplayServer(
        engine: MidiProEngine(),
        store: SoundfontStore(),
        // For music cast from a phone.
        castPlayer: JustAudioCastPlayer(),
        name: widget.name,
        tokens: _tokens,
        onTokens: (t) async => (await SharedPreferences.getInstance()).setStringList(_tokensKey, t.toList()),
        advertise: (name, port) async => _advertiser?.start(name: name, port: port, addresses: await localIpv4Addresses()),
      );
      unawaited(_open());
    }
    _display.addListener(_changed);
  }

  Future<void> _open() async {
    try {
      _tokens.addAll((await SharedPreferences.getInstance()).getStringList(_tokensKey) ?? const []);
      await _server.start();
    } catch (_) {
      if (mounted) setState(() => _display.error = 'The TV could not open its door on the network.');
    }
  }

  @override
  void dispose() {
    _hide?.cancel();
    _display.removeListener(_changed);
    _keys.dispose();
    _playFocus.dispose();
    if (!_awake.isCompleted) _awake.complete();
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    if (_ownsServer) {
      unawaited(_advertiser?.stop());
      unawaited(_server.stop());
    }
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _show() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 6), () {
      if (mounted) _hideBar();
    });
    if (!_bar) {
      setState(() => _bar = true);
      // The ring starts on play/pause, once the bar can take the focus.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _bar) _playFocus.requestFocus();
      });
    }
  }

  void _hideBar() {
    _hide?.cancel();
    setState(() => _bar = false);
    _keys.requestFocus();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final k = event.logicalKey;
    final casting = _display.cast != null;
    final playing = _display.file != null || casting;
    if (k == LogicalKeyboardKey.mediaPlayPause || k == LogicalKeyboardKey.mediaPlay || k == LogicalKeyboardKey.mediaPause) {
      casting ? _server.ask('toggle') : unawaited(_server.togglePlay());
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.mediaFastForward) {
      casting ? _server.ask('seekForward') : unawaited(_server.skip(tvSkipSeconds));
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.mediaRewind) {
      casting ? _server.ask('seekBack') : unawaited(_server.skip(-tvSkipSeconds));
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.mediaTrackNext) {
      _server.ask('next');
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.mediaTrackPrevious) {
      _server.ask('previous');
      return KeyEventResult.handled;
    }
    // While a song is on, the first press of an arrow or OK only brings the bar; the bar's buttons take it from there.
    if (playing && !_bar && (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight || k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowDown || k == LogicalKeyboardKey.select || k == LogicalKeyboardKey.enter)) {
      _show();
      return KeyEventResult.handled;
    }
    if (_bar) _show();
    return KeyEventResult.ignored;
  }

  void _back() {
    if (_bar) {
      _hideBar();
    } else if (_display.phone != null) {
      unawaited(_server.disconnect());
    } else if (widget.exitable) {
      // pop(), not maybePop(): this screen's PopScope refuses a pop, which would only call _back again, for ever.
      Navigator.of(context).pop();
    } else {
      SystemNavigator.pop();
    }
  }

  List<StageLine> _linesOf(TvDisplay d) {
    final file = d.file;
    if (file == null) return const [];
    return [
      for (final l in file.lines) StageLine([for (final w in l.words) StageWord((file.secondsAt(w.tick) * 1000).round(), w.text)]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final d = _display;
    final file = d.file;
    if (!identical(file, _linesFor)) {
      _linesFor = file;
      _lines = _linesOf(d);
    }
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Focus(
        focusNode: _keys,
        autofocus: true,
        onKeyEvent: _onKey,
        child: Scaffold(
          backgroundColor: Colors.black,
          // Every TV screen is laid out as a 1920 x 1080 picture and scaled to fit, inside a margin: a TV may show less
          // than its whole panel (overscan) and may count its pixels differently, and nothing must be cut off.
          body: Center(
            child: FractionallySizedBox(
              widthFactor: _tvSafe,
              heightFactor: _tvSafe,
              child: FittedBox(
                key: const Key('tv-fit'),
                fit: BoxFit.contain,
                child: ClipRect(
                  child: SizedBox(
                    width: 1920,
                    height: 1080,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        d.cast != null ? _castView(d) : file == null ? _Waiting(name: _server.name, pin: _server.pin, error: d.error, onLeave: widget.exitable ? _back : null, update: widget.update) : _song(d),
                        // The song goes on while a phone whose line broke is waited for.
                        if (d.away)
                          const Align(
                            alignment: Alignment.topCenter,
                            child: Padding(
                              padding: EdgeInsets.all(12),
                              child: Chip(key: Key('tv-away'), avatar: Icon(Icons.sync_rounded, size: 18), label: Text('Looking for the phone…')),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Music from the phone: the cover large, the song and the artist, how far it is. The remote's buttons ask the phone.
  Widget _castView(TvDisplay d) {
    final cast = d.cast!;
    if (!identical(d.castLines, _castLinesFor)) {
      _castLinesFor = d.castLines;
      _castStage = [for (final (ms, text) in d.castLines) StageLine.whole(ms, text)];
    }
    final withWords = _castStage.isNotEmpty;
    return Stack(
      fit: StackFit.expand,
      children: [
        Container(decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF080A14), Color(0xFF1B1038)]))),
        if (withWords)
          Row(
            key: const Key('tv-cast'),
            children: [
              SizedBox(
                width: 520,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(48, 48, 0, 48),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: SizedBox(
                          width: 320,
                          height: 320,
                          child: cast.artUrl == null
                              ? const ColoredBox(color: Colors.white12, child: Icon(Icons.music_note_rounded, size: 120, color: Colors.white54))
                              : Image.network(cast.artUrl!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const ColoredBox(color: Colors.white12, child: Icon(Icons.music_note_rounded, size: 120, color: Colors.white54))),
                        ),
                      ),
                      const SizedBox(height: 24),
                      Text(cast.title, key: const Key('tv-cast-title'), maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 36, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      Text(cast.artist, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 24)),
                      const SizedBox(height: 20),
                      ValueListenableBuilder<int>(
                        valueListenable: d.position,
                        builder: (context, ms, _) => Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            LinearProgressIndicator(value: cast.durationMs <= 0 ? null : (ms / cast.durationMs).clamp(0.0, 1.0), minHeight: 6, backgroundColor: Colors.white24),
                            const SizedBox(height: 6),
                            Text(cast.durationMs <= 0 ? _clock(ms) : '${_clock(ms)} / ${_clock(cast.durationMs)}', style: const TextStyle(color: Colors.white60, fontSize: 20)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: ProviderScope(
                  overrides: [stagePartsProvider.overrideWithValue((upright: _noParts, sideways: _noParts))],
                  child: LyricStage(
                    key: const Key('tv-cast-words'),
                    lines: _castStage,
                    position: d.position,
                    backdrop: backdrop,
                    onBackdrop: changeBackdrop,
                    onBackdropSettings: reloadBackdrop,
                    onClose: () {},
                    emptyText: '',
                  ),
                ),
              ),
            ],
          )
        else
        Center(
          key: const Key('tv-cast'),
          child: Padding(
            padding: const EdgeInsets.all(48),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: SizedBox(
                    width: 420,
                    height: 420,
                    child: cast.artUrl == null
                        ? const ColoredBox(color: Colors.white12, child: Icon(Icons.music_note_rounded, size: 160, color: Colors.white54))
                        : Image.network(cast.artUrl!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const ColoredBox(color: Colors.white12, child: Icon(Icons.music_note_rounded, size: 160, color: Colors.white54))),
                  ),
                ),
                const SizedBox(width: 48),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(cast.title, key: const Key('tv-cast-title'), maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 56, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 12),
                      Text(cast.artist, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 34)),
                      const SizedBox(height: 32),
                      ValueListenableBuilder<int>(
                        valueListenable: d.position,
                        builder: (context, ms, _) => Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            LinearProgressIndicator(value: cast.durationMs <= 0 ? null : (ms / cast.durationMs).clamp(0.0, 1.0), minHeight: 8, backgroundColor: Colors.white24),
                            const SizedBox(height: 8),
                            Text(cast.durationMs <= 0 ? _clock(ms) : '${_clock(ms)} / ${_clock(cast.durationMs)}', style: const TextStyle(color: Colors.white60, fontSize: 24)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: AnimatedSlide(
            duration: const Duration(milliseconds: 200),
            offset: _bar ? Offset.zero : const Offset(0, 1.2),
            child: _TvBar(display: d, server: _server, visible: _bar, playFocus: _playFocus, onBack: _back, cast: true),
          ),
        ),
      ],
    );
  }

  static String _clock(int ms) {
    final s = ms ~/ 1000;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  Widget _song(TvDisplay d) {
    final file = d.file!;
    return Stack(
      fit: StackFit.expand,
      children: [
        // The stage shows only the words and the song's name at the start: the TV has no touch and its own bar.
        ProviderScope(
          overrides: [
            stagePartsProvider.overrideWithValue((upright: _onlyIntro, sideways: _onlyIntro)),
          ],
          child: LyricStage(
            lines: _lines,
            position: d.position,
            backdrop: backdrop,
            onBackdrop: changeBackdrop,
            onBackdropSettings: reloadBackdrop,
            onClose: () {},
            title: file.title,
            introTitle: file.title,
            introArtist: file.artist,
            emptyText: 'This song has no words in it.',
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: AnimatedSlide(
            duration: const Duration(milliseconds: 200),
            offset: _bar ? Offset.zero : const Offset(0, 1.2),
            child: _TvBar(display: d, server: _server, visible: _bar, playFocus: _playFocus, onBack: _back),
          ),
        ),
      ],
    );
  }

  static const _onlyIntro = StageParts({StagePart.intro});
  static const _noParts = StageParts({});
}

/// The page before a phone is connected: what to do, and the four digits.
class _Waiting extends StatelessWidget {
  const _Waiting({required this.name, required this.pin, this.error, this.onLeave, this.update});

  final Widget? update;

  final String name;
  final String pin;
  final String? error;
  final VoidCallback? onLeave;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Container(
      key: const Key('tv-waiting'),
      decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF080A14), Color(0xFF1B1038)])),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          // A small screen (a phone used as the TV) shrinks all of it to fit, so the code is always seen.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.mic_external_on_rounded, size: 96, color: Colors.white.withValues(alpha: 0.9)),
                  const SizedBox(height: 16),
                  Text('RemoteTunes TV', style: theme.displayMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  Text(name, style: theme.headlineSmall?.copyWith(color: Colors.white70)),
                  const SizedBox(height: 40),
                  Text('On your phone, open Karaoke, play a song and tap the TV button.', textAlign: TextAlign.center, style: theme.headlineSmall?.copyWith(color: Colors.white)),
                  const SizedBox(height: 24),
                  Text('Ask for the code:', style: theme.titleLarge?.copyWith(color: Colors.white70)),
                  const SizedBox(height: 8),
                  Text(pin, key: const Key('tv-pin'), style: const TextStyle(color: Colors.white, fontSize: 96, fontWeight: FontWeight.w900, letterSpacing: 24)),
                  if (error != null) Padding(padding: const EdgeInsets.only(top: 16), child: Text(error!, key: const Key('tv-error'), style: theme.titleLarge?.copyWith(color: Colors.amberAccent))),
                  if (update != null) ...[const SizedBox(height: 32), update!],
                  if (onLeave != null) ...[
                    const SizedBox(height: 32),
                    _TvButton(key: const Key('tv-leave'), icon: Icons.arrow_back_rounded, label: 'Back', onPressed: onLeave!),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The buttons on the TV: the player's, the speed and the key. A strong ring shows which one the remote is on.
class _TvBar extends StatelessWidget {
  const _TvBar({required this.display, required this.server, required this.visible, required this.playFocus, required this.onBack, this.cast = false});

  final TvDisplay display;
  final TvDisplayServer server;
  final bool visible;
  final FocusNode playFocus;
  final VoidCallback onBack;

  /// Music from the phone: only the player's buttons, and each asks the phone.
  final bool cast;

  @override
  Widget build(BuildContext context) {
    final speed = (display.tempo * 100).round();
    final key = display.key == 0 ? '0' : (display.key > 0 ? '+${display.key}' : '${display.key}');
    return ExcludeFocus(
      excluding: !visible,
      child: FocusTraversalGroup(
        child: Container(
          key: const Key('tv-bar'),
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 20),
          decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Colors.black87, Colors.transparent])),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _TvButton(key: const Key('tv-previous'), icon: Icons.skip_previous_rounded, label: 'Previous', onPressed: () => server.ask('previous')),
              _TvButton(key: const Key('tv-rewind'), icon: Icons.replay_10_rounded, label: '10 s', onPressed: () => cast ? server.ask('seekBack') : server.skip(-tvSkipSeconds)),
              _TvButton(key: const Key('tv-play'), icon: display.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, label: display.playing ? 'Pause' : 'Play', focusNode: playFocus, onPressed: () => cast ? server.ask('toggle') : server.togglePlay()),
              _TvButton(key: const Key('tv-forward'), icon: Icons.forward_10_rounded, label: '10 s', onPressed: () => cast ? server.ask('seekForward') : server.skip(tvSkipSeconds)),
              _TvButton(key: const Key('tv-next'), icon: Icons.skip_next_rounded, label: 'Next', onPressed: () => server.ask('next')),
              if (!cast) ...[
              const SizedBox(width: 24),
              _TvButton(key: const Key('tv-slower'), icon: Icons.remove_rounded, label: 'Slower', onPressed: () => server.ask('tempoDown')),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Text('$speed%', key: const Key('tv-speed'), style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w700))),
              _TvButton(key: const Key('tv-faster'), icon: Icons.add_rounded, label: 'Faster', onPressed: () => server.ask('tempoUp')),
              const SizedBox(width: 24),
              _TvButton(key: const Key('tv-key-down'), icon: Icons.arrow_downward_rounded, label: 'Key', onPressed: () => server.ask('keyDown')),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Text('Key $key', key: const Key('tv-key'), style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w700))),
              _TvButton(key: const Key('tv-key-up'), icon: Icons.arrow_upward_rounded, label: 'Key', onPressed: () => server.ask('keyUp')),
              ],
              const SizedBox(width: 24),
              _TvButton(key: const Key('tv-stop'), icon: Icons.tv_off_rounded, label: 'Stop', onPressed: onBack),
            ],
          ),
        ),
      ),
    );
  }
}

/// A button for a remote: big, with a thick white ring while it is the one the arrows are on.
class _TvButton extends StatelessWidget {
  const _TvButton({super.key, required this.icon, required this.label, required this.onPressed, this.focusNode});

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Tooltip(
          message: label,
          child: IconButton.filledTonal(
            focusNode: focusNode,
            iconSize: 40,
            onPressed: onPressed,
            icon: Icon(icon),
            style: ButtonStyle(
              minimumSize: const WidgetStatePropertyAll(Size(72, 72)),
              side: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.focused) ? const BorderSide(color: Colors.white, width: 5) : null),
              backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.focused) ? const Color(0xFF6C4DFF) : Colors.white24),
              foregroundColor: const WidgetStatePropertyAll(Colors.white),
            ),
          ),
        ),
      );
}
