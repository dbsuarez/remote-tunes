/// The pieces the TV screens are made of: a button for a remote (a strong ring and the skin's colour while the arrows are on it) and
/// the colours every TV screen takes from the skin the owner chose.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/skin.dart';

/// The text colour that reads on the skin's background.
Color tvInk(Skin skin) => skin.background.computeLuminance() > 0.5 ? Colors.black : Colors.white;

/// A focusable thing for a remote: [builder] draws it, told whether the arrows are on it. OK or select presses it.
class TvFocus extends StatefulWidget {
  const TvFocus({super.key, required this.skin, required this.onPressed, required this.builder, this.autofocus = false, this.focusNode, this.circle = false, this.padding = const EdgeInsets.symmetric(horizontal: 22, vertical: 14), this.radius, this.onFocused});

  final Skin skin;
  final VoidCallback onPressed;
  final Widget Function(BuildContext context, bool focused, Color ink) builder;
  final bool autofocus;
  final FocusNode? focusNode;
  final bool circle;
  final EdgeInsets padding;

  /// Corner radius (default: the skin's).
  final double? radius;

  /// Told when the arrows arrive on it.
  final VoidCallback? onFocused;

  @override
  State<TvFocus> createState() => _TvFocusState();
}

class _TvFocusState extends State<TvFocus> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final skin = widget.skin;
    final radius = BorderRadius.circular(widget.radius ?? skin.cardRadius);
    final OutlinedBorder shape = widget.circle ? const CircleBorder() : RoundedRectangleBorder(borderRadius: radius);
    // On the ring the text takes the colour that reads on the accent.
    final ink = _focused ? (skin.primary.computeLuminance() > 0.5 ? Colors.black : Colors.white) : tvInk(skin);
    return Material(
      color: Colors.transparent,
      shape: shape,
      child: InkWell(
        focusNode: widget.focusNode,
        autofocus: widget.autofocus,
        customBorder: shape,
        onTap: widget.onPressed,
        onFocusChange: (f) {
          setState(() => _focused = f);
          if (f) widget.onFocused?.call();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: widget.circle ? EdgeInsets.zero : widget.padding,
          decoration: ShapeDecoration(
            shape: shape,
            color: _focused ? skin.primary : skin.surfaceHigh.withValues(alpha: 0.75),
          ),
          // The ring: the same on every skin, thick enough to be seen across a room. Drawn inside the edge: around it, a list
          // would cut it off.
          foregroundDecoration: ShapeDecoration(shape: shape.copyWith(side: _focused ? BorderSide(color: tvInk(skin).withValues(alpha: 0.9), width: 4) : BorderSide.none)),
          child: widget.builder(context, _focused, ink),
        ),
      ),
    );
  }
}

/// A text box the remote can leave: up and down always go on to what is above or below, left and right once the cursor is at the
/// start or the end of the words. Without it a text box keeps the arrows for its cursor and the ring could never get out.
class TvLeaveWithArrows extends StatelessWidget {
  const TvLeaveWithArrows({super.key, required this.controller, required this.child});

  final TextEditingController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) => Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: (node, event) {
          if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
          final at = controller.selection;
          final TraversalDirection? go = switch (event.logicalKey) {
            LogicalKeyboardKey.arrowUp => TraversalDirection.up,
            LogicalKeyboardKey.arrowDown => TraversalDirection.down,
            LogicalKeyboardKey.arrowLeft when !at.isValid || (at.isCollapsed && at.baseOffset <= 0) => TraversalDirection.left,
            LogicalKeyboardKey.arrowRight when !at.isValid || (at.isCollapsed && at.baseOffset >= controller.text.length) => TraversalDirection.right,
            _ => null,
          };
          if (go == null) return KeyEventResult.ignored;
          FocusManager.instance.primaryFocus?.focusInDirection(go);
          return KeyEventResult.handled;
        },
        child: child,
      );
}

/// The digit of a number key (the row above the letters, or the number pad), or null.
String? tvDigitOf(LogicalKeyboardKey k) {
  const row = [LogicalKeyboardKey.digit0, LogicalKeyboardKey.digit1, LogicalKeyboardKey.digit2, LogicalKeyboardKey.digit3, LogicalKeyboardKey.digit4, LogicalKeyboardKey.digit5, LogicalKeyboardKey.digit6, LogicalKeyboardKey.digit7, LogicalKeyboardKey.digit8, LogicalKeyboardKey.digit9];
  const pad = [LogicalKeyboardKey.numpad0, LogicalKeyboardKey.numpad1, LogicalKeyboardKey.numpad2, LogicalKeyboardKey.numpad3, LogicalKeyboardKey.numpad4, LogicalKeyboardKey.numpad5, LogicalKeyboardKey.numpad6, LogicalKeyboardKey.numpad7, LogicalKeyboardKey.numpad8, LogicalKeyboardKey.numpad9];
  final i = row.indexOf(k);
  if (i >= 0) return '$i';
  final j = pad.indexOf(k);
  return j >= 0 ? '$j' : null;
}
