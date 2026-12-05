import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../screen_awake.dart';

/// What [NightShell] gives the screen that uses it.
class NightHelper {
  NightHelper._(this._state);

  final _NightShellState _state;

  /// The dim white of everything on a night screen.
  static const dim = Color(0x55FFFFFF);

  /// Whether the buttons are showing (after a tap, for a few seconds).
  bool get buttonsShown => _state._buttons;

  /// Runs a button's action: keeps the buttons up and says nothing if it fails (a dark screen has no room for errors).
  Future<void> run(Future<void> Function() action) => _state._run(action);

  /// A round dim button.
  Widget button(String key, String tooltip, IconData icon, VoidCallback? onPressed, {double size = 36}) => IconButton(
        key: Key(key),
        tooltip: tooltip,
        color: dim,
        iconSize: size,
        icon: Icon(icon),
        onPressed: onPressed,
      );

  /// The place for the buttons: a hint before the first tap, then [buttons].
  Widget controls({required double height, required Widget Function() buttons}) => SizedBox(
        height: height,
        child: !buttonsShown ? const Text('Tap for controls', style: TextStyle(color: Color(0x22FFFFFF), fontSize: 12)) : buttons(),
      );
}

/// A nearly black screen for a dark room: the time, then what [builder] puts under it. The screen stays on and as dim as the phone
/// allows, and a tap shows the buttons for a few seconds. (The Ambience and the music night screens differ only in what is under
/// the time.)
class NightShell extends StatefulWidget {
  const NightShell({super.key, required this.listenable, required this.builder, this.now});

  /// What the screen shows changes with this.
  final Listenable listenable;
  final DateTime Function()? now;
  final List<Widget> Function(BuildContext context, NightHelper night) builder;

  @override
  State<NightShell> createState() => _NightShellState();
}

class _NightShellState extends State<NightShell> {
  final _leaving = Completer<void>();
  Timer? _clock;
  Timer? _hide;
  bool _buttons = false;
  late final _helper = NightHelper._(this);

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
    unawaited(ScreenAwake.during(() => _leaving.future));
    unawaited(ScreenDim.set(0.01));
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));
  }

  @override
  void dispose() {
    _clock?.cancel();
    _hide?.cancel();
    _leaving.complete();
    unawaited(ScreenDim.set(null));
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    super.dispose();
  }

  /// Shows the buttons for a few seconds.
  void _wake() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _buttons = false);
    });
    setState(() => _buttons = true);
  }

  Future<void> _run(Future<void> Function() action) async {
    _wake();
    try {
      await action();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final time = TimeOfDay.fromDateTime((widget.now ?? DateTime.now)()).format(context);
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        key: const Key('night-screen'),
        behavior: HitTestBehavior.opaque,
        onTap: _wake,
        child: SafeArea(
          child: Center(
            child: ListenableBuilder(
              listenable: widget.listenable,
              builder: (context, _) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(time, key: const Key('night-time'), style: const TextStyle(color: NightHelper.dim, fontSize: 64)),
                  ),
                  const SizedBox(height: 8),
                  ...widget.builder(context, _helper),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
