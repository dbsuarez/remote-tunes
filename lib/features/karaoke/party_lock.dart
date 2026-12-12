/// Party lock: instead of locking the phone (Android may then stop the app, and the TV and the guests lose it), the screen takes no
/// touches while the party goes on. With a TV showing the party the phone goes black and dim; on its own (a phone or tablet that is
/// the screen) everything stays in sight and only the touches are kept out, with a small lock in the corner. Holding the lock
/// brings the party back.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/screen_awake.dart';

class PartyLock extends StatefulWidget {
  const PartyLock({super.key, this.holdFor = const Duration(milliseconds: 1500), this.showFor = const Duration(seconds: 4), this.blackout = true});

  /// Black and dim (a TV shows the party); off: the screen stays as it is, only touches are kept out.
  final bool blackout;

  /// How long the button is held to unlock, and how long it stays after a touch.
  final Duration holdFor;
  final Duration showFor;

  /// [blackout]: a TV shows the party, so this screen goes black and dim. Off, the party stays in sight here (and a video on this
  /// phone goes on, as what is under the lock is still drawn).
  static Future<void> show(BuildContext context, {bool blackout = true}) => Navigator.of(context).push(PageRouteBuilder<void>(
      opaque: false, barrierColor: null, transitionDuration: Duration.zero, reverseTransitionDuration: Duration.zero, pageBuilder: (_, __, ___) => PartyLock(blackout: blackout)));

  @override
  State<PartyLock> createState() => _PartyLockState();
}

class _PartyLockState extends State<PartyLock> with SingleTickerProviderStateMixin {
  late final _held = AnimationController(vsync: this, duration: widget.holdFor)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted) Navigator.of(context).pop();
    });
  Timer? _hide;
  bool _shown = true;

  @override
  void initState() {
    super.initState();
    if (widget.blackout) unawaited(ScreenDim.set(0.01));
    _wake();
  }

  @override
  void dispose() {
    _hide?.cancel();
    _held.dispose();
    if (widget.blackout) unawaited(ScreenDim.set(null));
    super.dispose();
  }

  void _wake() {
    _hide?.cancel();
    _hide = Timer(widget.showFor, () {
      if (!mounted) return;
      if (_held.isAnimating) return _wake();
      setState(() => _shown = false);
    });
    if (!_shown) setState(() => _shown = true);
  }

  void _letGo() {
    if (_held.status != AnimationStatus.completed) _held.reset();
  }

  static const _dim = Color(0x99FFFFFF);

  /// On its own (no TV) the party stays in sight: only a small lock in the top right corner, faint until the screen is touched.
  Widget _corner() => SafeArea(
        child: Align(
          alignment: Alignment.topRight,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 300),
              opacity: _shown ? 1 : 0.45,
              child: Tooltip(
                message: 'Hold to unlock',
                triggerMode: TooltipTriggerMode.manual,
                child: Listener(
                  key: const Key('party-unlock'),
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (_) => _held.forward(from: 0),
                  onPointerUp: (_) => _letGo(),
                  onPointerCancel: (_) => _letGo(),
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: const BoxDecoration(color: Color(0x99000000), shape: BoxShape.circle),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Positioned.fill(
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: AnimatedBuilder(animation: _held, builder: (_, __) => CircularProgressIndicator(value: _held.value, strokeWidth: 3, color: Colors.white, backgroundColor: const Color(0x22FFFFFF))),
                          ),
                        ),
                        const Icon(Icons.lock_rounded, key: Key('party-lock-small'), color: Colors.white, size: 20),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _wake();
        },
        child: Material(
          color: widget.blackout ? Colors.black : Colors.transparent,
          child: Listener(
            key: const Key('party-lock-screen'),
            behavior: HitTestBehavior.opaque,
            onPointerDown: (_) => _wake(),
            child: SizedBox.expand(
              child: !widget.blackout
                  ? _corner()
                  : !_shown
                  ? null
                  : Align(
                      alignment: Alignment.center,
                      child: SizedBox(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Listener(
                            key: const Key('party-unlock'),
                            behavior: HitTestBehavior.opaque,
                            onPointerDown: (_) => _held.forward(from: 0),
                            onPointerUp: (_) => _letGo(),
                            onPointerCancel: (_) => _letGo(),
                            child: SizedBox(
                              width: 96,
                              height: 96,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  Positioned.fill(
                                    child: Padding(
                                      padding: const EdgeInsets.all(8),
                                      child: AnimatedBuilder(animation: _held, builder: (_, __) => CircularProgressIndicator(value: _held.value, color: Colors.white, backgroundColor: const Color(0x33FFFFFF))),
                                    ),
                                  ),
                                  const Icon(Icons.lock_rounded, color: _dim, size: 36),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          const Text('Hold to unlock', style: TextStyle(color: _dim, fontSize: 18)),
                          const SizedBox(height: 6),
                          const Text('The party goes on. Leave the power button alone.', style: TextStyle(color: Color(0x99FFFFFF), fontSize: 14)),
                        ],
                      ),
                    ),
                    ),
            ),
          ),
        ),
      );
}
