import 'dart:async';

import 'package:flutter/material.dart';

/// One line of text. When it does not fit it slides to its end and back again, resting at each; when it
/// fits it just sits there, centered. With animations switched off on the phone it is cut with dots.
class ScrollingText extends StatefulWidget {
  const ScrollingText(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  /// How long it rests at an end, and how fast it moves (points a second).
  static const rest = Duration(seconds: 2);
  static const speed = 30.0;

  @override
  State<ScrollingText> createState() => _ScrollingTextState();
}

class _ScrollingTextState extends State<ScrollingText> {
  final _scroll = ScrollController();
  Timer? _next;
  bool _forward = true;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(ScrollingText old) {
    super.didUpdateWidget(old);
    if (old.text == widget.text) return;
    _next?.cancel();
    _forward = true;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _schedule();
  }

  void _schedule() {
    _next?.cancel();
    _next = Timer(ScrollingText.rest, _move);
  }

  Future<void> _move() async {
    if (!mounted) return;
    final far = _scroll.hasClients ? _scroll.position.maxScrollExtent : 0.0;
    // Nothing to do while it fits; looked at again later (the page may change size).
    if (far <= 0) return _schedule();
    final text = widget.text;
    await _scroll.animateTo(
      _forward ? far : 0,
      duration: Duration(milliseconds: (far / ScrollingText.speed * 1000).round().clamp(500, 60000)),
      curve: Curves.linear,
    );
    if (!mounted || text != widget.text) return;
    _forward = !_forward;
    _schedule();
  }

  @override
  void dispose() {
    _next?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return Text(widget.text, style: widget.style, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center);
    }
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        // Only it moves itself, so it takes no swipes from the page.
        physics: const NeverScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: box.maxWidth),
          child: Text(widget.text, style: widget.style, maxLines: 1, softWrap: false, textAlign: TextAlign.center),
        ),
      ),
    );
  }
}
