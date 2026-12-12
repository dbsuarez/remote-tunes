/// Party lock: instead of locking the phone (Android may then stop the app, and the TV and the guests lose it), the screen takes no
/// touches while the party goes on. With a TV showing the party the phone goes black and dim; on its own (a phone or tablet that is
/// the screen) everything stays in sight and only the touches are kept out. Holding the button it shows brings the party back.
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
              child: !_shown
                  ? null
                  : Align(
                      alignment: widget.blackout ? Alignment.center : const Alignment(0, 0.82),
                      child: Container(
                      padding: widget.blackout ? EdgeInsets.zero : const EdgeInsets.fromLTRB(20, 12, 20, 14),
                      decoration: widget.blackout ? null : BoxDecoration(color: const Color(0xCC000000), borderRadius: BorderRadius.circular(20)),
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
                          Text(widget.blackout ? 'The party goes on. Leave the power button alone.' : 'Locked: touches do nothing. The party goes on.',
                              style: const TextStyle(color: Color(0x99FFFFFF), fontSize: 14)),
                        ],
                      ),
                    ),
                    ),
            ),
          ),
        ),
      );
}
