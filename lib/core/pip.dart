/// The small floating window (Android's "picture in picture"): the karaoke stage keeps playing in it, smaller, when the app is
/// left. A screen with a stage asks for it while it shows ([Pip.want]) and lets go when it closes ([Pip.release]); the newest
/// one asking wins. The owner chooses in the settings whether it comes by itself on Home, only from the button, or never.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// [auto]: leaving the app (Home) shrinks the stage into the small window. [button]: only the small-window button does.
/// [off]: never (leaving the app works as before).
enum PipMode { auto, button, off }

const pipModeKey = 'pip_mode';

class Pip {
  Pip._();

  static const _channel = MethodChannel('remotetunes/pip');

  /// The app is in the small window now: the screens show only their stage.
  static final ValueNotifier<bool> showing = ValueNotifier(false);

  /// The choice of the settings (read at start and when it is changed).
  static final ValueNotifier<PipMode> mode = ValueNotifier(PipMode.auto);

  static bool? _available;
  static bool _listening = false;

  /// The screens asking for the small window, newest last, with the shape each wants.
  static final List<(Object, Size)> _holders = [];

  /// Whether this phone has the small window (Android 8 and later, not every phone). Asked once.
  static Future<bool> available() async {
    if (_available != null) return _available!;
    try {
      _available = await _channel.invokeMethod<bool>('available') ?? false;
    } catch (_) {
      _available = false;
    }
    return _available!;
  }

  /// For tests: as if the phone had it (or not), with no window really opened.
  @visibleForTesting
  static void fake({required bool available, PipMode mode = PipMode.auto}) {
    _available = available;
    Pip.mode.value = mode;
    showing.value = false;
    _inPip = false;
    _entering = null;
    _enteringEnd?.cancel();
    _holders.clear();
  }

  /// What Android said last: the app is in the small window.
  static bool _inPip = false;

  /// When Android said the small window is about to come (null: not coming). The stage shrinks as it is now, before the window
  /// gets smaller, so it is not laid out again for a stamp-sized screen. Given up after a moment if the window never came.
  static DateTime? _entering;
  static Timer? _enteringEnd;
  static const _enteringFor = Duration(seconds: 3);

  static void _set() => showing.value = _inPip || _entering != null;

  static void _listen() {
    if (_listening) return;
    _listening = true;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'entering':
          _entering = DateTime.now();
          _enteringEnd?.cancel();
          _enteringEnd = Timer(_enteringFor, () {
            _entering = null;
            unawaited(refresh());
          });
        case 'changed':
          // (False straight after "entering": the window could not be opened.)
          _inPip = call.arguments == true;
          _entering = null;
          _enteringEnd?.cancel();
      }
      _set();
    });
    WidgetsBinding.instance.addObserver(_Watch());
  }

  /// Asks Android whether the app is in the small window now (the "changed" notice does not always come on every phone: the
  /// stage stayed without its buttons on the full screen, or showed them, and the keypad, in the small window).
  @visibleForTesting
  static Future<void> refresh() async {
    try {
      final now = await _channel.invokeMethod<bool>('state');
      if (now == null) return;
      _inPip = now;
      if (now) {
        _entering = null;
        _enteringEnd?.cancel();
      }
      _set();
    } catch (_) {}
  }

  /// Back to the full screen: a tap on the small window that reached the app (some phones then show no menu of their own).
  static Future<void> expand() async {
    try {
      await _channel.invokeMethod<bool>('expand');
    } catch (_) {}
  }

  static Future<PipMode> load() async {
    try {
      final name = (await SharedPreferences.getInstance()).getString(pipModeKey);
      mode.value = PipMode.values.asNameMap()[name] ?? PipMode.auto;
    } catch (_) {}
    return mode.value;
  }

  static Future<void> setMode(PipMode m) async {
    mode.value = m;
    try {
      await (await SharedPreferences.getInstance()).setString(pipModeKey, m.name);
    } catch (_) {}
    await _apply();
  }

  /// [holder] shows a stage of the shape [shape] (its width and height): leaving the app may shrink it into the small window.
  static Future<void> want(Object holder, {Size shape = const Size(16, 9)}) async {
    _listen();
    _holders.removeWhere((h) => identical(h.$1, holder));
    _holders.add((holder, shape));
    await load();
    await _apply();
  }

  /// [holder]'s stage has a new shape (the screen turned, or it was upright for a moment when the screen opened): the small
  /// window takes it. [holder] keeps its place among the screens asking; nothing is sent unless it is the one in front.
  static Future<void> reshape(Object holder, Size shape) async {
    // Never while the small window is there or coming: Android then lays it out again and, on some phones, loses its menu.
    if (showing.value) return;
    final i = _holders.indexWhere((h) => identical(h.$1, holder));
    if (i < 0 || _holders[i].$2 == shape) return;
    _holders[i] = (holder, shape);
    if (i == _holders.length - 1) await _apply();
  }

  /// [holder] no longer shows its stage (closed, or the song went to a TV).
  static Future<void> release(Object holder) async {
    final had = _holders.length;
    _holders.removeWhere((h) => identical(h.$1, holder));
    if (_holders.length != had) await _apply();
  }

  static bool wanted(Object holder) => _holders.isNotEmpty && identical(_holders.last.$1, holder);

  static Map<String, Object?> _shape(Size s) => {'w': (s.width * 100).round(), 'h': (s.height * 100).round()};

  static Future<void> _apply() async {
    if (!await available()) return;
    final top = _holders.isEmpty ? null : _holders.last;
    try {
      await _channel.invokeMethod<void>('set', {'auto': top != null && mode.value == PipMode.auto, ..._shape(top?.$2 ?? const Size(16, 9))});
    } catch (_) {}
  }

  /// Shrinks the app into the small window now (the button). False where it cannot.
  static Future<bool> enter() async {
    if (!await available()) return false;
    _listen();
    final top = _holders.isEmpty ? null : _holders.last;
    try {
      return await _channel.invokeMethod<bool>('enter', _shape(top?.$2 ?? const Size(16, 9))) ?? false;
    } catch (_) {
      return false;
    }
  }
}

/// Asks Android again when the window changes size (the small window came or went).
class _Watch with WidgetsBindingObserver {
  bool _asking = false;

  @override
  void didChangeMetrics() {
    // Once per frame at most (the window changes size many times as it shrinks).
    if (_asking) return;
    _asking = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _asking = false;
      unawaited(Pip.refresh());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(Pip.refresh());
  }
}

/// The small-window button: shown only on a phone that has it, and unless the owner turned it off.
class PipButton extends StatefulWidget {
  const PipButton({super.key, this.color, this.round});

  final Color? color;

  /// Draws the button itself (the party stage's round ones); null: a plain [IconButton].
  final Widget Function(VoidCallback onTap)? round;

  @override
  State<PipButton> createState() => _PipButtonState();
}

class _PipButtonState extends State<PipButton> {
  bool _has = false;

  @override
  void initState() {
    super.initState();
    Pip.available().then((v) {
      if (mounted && v) setState(() => _has = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_has) return const SizedBox.shrink();
    return ValueListenableBuilder<PipMode>(
      valueListenable: Pip.mode,
      builder: (context, mode, _) {
        if (mode == PipMode.off) return const SizedBox.shrink();
        void go() => unawaited(Pip.enter());
        return widget.round?.call(go) ??
            IconButton(key: const Key('pip-button'), tooltip: 'Small window', icon: Icon(Icons.picture_in_picture_alt_rounded, color: widget.color), onPressed: go);
      },
    );
  }
}

/// [child] drawn at [shape] (the size it is laid out at) and shrunk to fit: in the small window the stage looks as it does on the
/// full screen, only smaller (its letters and buttons are sized for a screen, not for a stamp). While not [on] it is drawn as it
/// is, the same widgets in the same places, so nothing below is made again when the window comes or goes (a video goes on).
/// With no [shape], the size it had last on the full screen; [onSize] is told that size each time it changes (the small window
/// is made of the same shape, so the stage fills it).
class PipScaled extends StatefulWidget {
  const PipScaled({super.key, this.on = true, this.shape, this.onSize, required this.child});

  final bool on;
  final Size? shape;
  final ValueChanged<Size>? onSize;
  final Widget child;

  @override
  State<PipScaled> createState() => _PipScaledState();
}

class _PipScaledState extends State<PipScaled> {
  Size _last = const Size(640, 360);
  Size? _told;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return LayoutBuilder(builder: (context, box) {
      final here = box.biggest;
      if (!widget.on && here.isFinite && !here.isEmpty) {
        _last = here;
        if (widget.onSize != null && here != _told) {
          _told = here;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) widget.onSize?.call(here);
          });
        }
      }
      final shape = widget.on ? (widget.shape ?? _last) : here;
      return ColoredBox(
        color: Colors.black,
        child: FittedBox(
          fit: BoxFit.contain,
          clipBehavior: Clip.hardEdge,
          child: SizedBox.fromSize(
            size: shape,
            child: MediaQuery(
              data: widget.on ? media.copyWith(size: shape, padding: EdgeInsets.zero, viewPadding: EdgeInsets.zero, viewInsets: EdgeInsets.zero) : media,
              child: widget.child,
            ),
          ),
        ),
      );
    });
  }
}
