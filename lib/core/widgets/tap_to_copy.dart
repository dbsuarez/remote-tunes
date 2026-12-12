import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../haptics.dart';

/// A QR code (or anything) that copies [text] when tapped, to paste it into a chat for guests who cannot scan. The
/// "copied" note shows on the code itself for a moment, so it is seen in a pop-up and on the party stage alike.
class TapToCopy extends StatefulWidget {
  const TapToCopy({super.key, required this.text, required this.child, this.note = 'Link copied'});

  final String text;
  final Widget child;

  /// What the note on the code says.
  final String note;

  @override
  State<TapToCopy> createState() => _TapToCopyState();
}

class _TapToCopyState extends State<TapToCopy> {
  bool _copied = false;
  Timer? _hide;

  Future<void> _copy() async {
    Haptics.selection();
    await Clipboard.setData(ClipboardData(text: widget.text));
    if (!mounted) return;
    setState(() => _copied = true);
    _hide?.cancel();
    _hide = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        hint: 'Tap to copy',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _copy,
          child: Stack(
            alignment: Alignment.center,
            children: [
              widget.child,
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: _copied ? 1 : 0,
                    duration: const Duration(milliseconds: 150),
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Container(
                          key: _copied ? const Key('tap-to-copy-note') : null,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.82), borderRadius: BorderRadius.circular(20)),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.check_rounded, color: Colors.white, size: 18),
                              const SizedBox(width: 6),
                              Text(widget.note, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
}
