import 'package:flutter/widgets.dart';

/// Keeps a page of settings, text or forms to a width that reads well: on a tablet (or a phone on its side) the page sits
/// in the middle instead of running across the whole screen. Narrower screens are left as they are.
class ReadableWidth extends StatelessWidget {
  const ReadableWidth({super.key, required this.child, this.maxWidth = readable});

  /// About 80 to 90 letters a line in the usual text size.
  static const readable = 760.0;

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child),
      );
}
