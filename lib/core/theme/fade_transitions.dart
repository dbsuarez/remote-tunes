import 'package:flutter/material.dart';

/// Pages fade into each other: a short, plain crossfade.
class FadePageTransitions extends PageTransitionsBuilder {
  const FadePageTransitions();

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation,
          Animation<double> secondaryAnimation, Widget child) =>
      FadeTransition(opacity: CurvedAnimation(parent: animation, curve: Curves.easeInOut), child: child);
}

/// Shows [child] and fades it in whenever [token] changes. The page itself is never rebuilt, so
/// scroll places and typed text stay.
class FadeOnChange extends StatefulWidget {
  const FadeOnChange({super.key, required this.token, required this.child});

  final Object token;
  final Widget child;

  @override
  State<FadeOnChange> createState() => _FadeOnChangeState();
}

class _FadeOnChangeState extends State<FadeOnChange> with SingleTickerProviderStateMixin {
  late final _fade = AnimationController(vsync: this, duration: const Duration(milliseconds: 220), value: 1);

  @override
  void didUpdateWidget(FadeOnChange old) {
    super.didUpdateWidget(old);
    if (old.token != widget.token) _fade.forward(from: 0);
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FadeTransition(opacity: CurvedAnimation(parent: _fade, curve: Curves.easeOut), child: widget.child);
}
