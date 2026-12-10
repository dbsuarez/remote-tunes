/// The pieces the TV screens are made of: a button for a remote (a strong ring and the skin's colour while the arrows are on it) and
/// the colours every TV screen takes from the skin the owner chose.
library;

import 'package:flutter/material.dart';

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
