/// The three panels of the web studio (library, songs, now playing) with a handle between them to drag. The widths are kept
/// in the browser, so the page opens as it was left.
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How wide the side panels are, and whether the right one shows.
class StudioSizes extends ChangeNotifier {
  StudioSizes({double left = defaultLeft, double right = defaultRight, bool rightOpen = true})
      : _left = left,
        _right = right,
        _rightOpen = rightOpen;

  static const defaultLeft = 300.0;
  static const defaultRight = 340.0;
  static const leftRange = (min: 200.0, max: 480.0);
  static const rightRange = (min: 260.0, max: 520.0);

  /// The least the middle panel may be left with.
  static const middleMin = 340.0;

  static const _key = 'rt.web.studio.sizes';

  double _left;
  double _right;
  bool _rightOpen;

  double get left => _left;
  double get right => _right;
  bool get rightOpen => _rightOpen;

  static Future<StudioSizes> load() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key);
      if (raw != null) {
        final j = jsonDecode(raw);
        if (j is Map) {
          double size(Object? v, double def, ({double min, double max}) r) => v is num ? v.toDouble().clamp(r.min, r.max) : def;
          return StudioSizes(left: size(j['l'], defaultLeft, leftRange), right: size(j['r'], defaultRight, rightRange), rightOpen: j['o'] != false);
        }
      }
    } catch (_) {}
    return StudioSizes();
  }

  Future<void> _save() async {
    try {
      await (await SharedPreferences.getInstance()).setString(_key, jsonEncode({'l': _left, 'r': _right, 'o': _rightOpen}));
    } catch (_) {}
  }

  void setLeft(double v) {
    _left = v.clamp(leftRange.min, leftRange.max);
    notifyListeners();
  }

  void setRight(double v) {
    _right = v.clamp(rightRange.min, rightRange.max);
    notifyListeners();
  }

  void toggleRight([bool? open]) {
    _rightOpen = open ?? !_rightOpen;
    notifyListeners();
    _save();
  }

  /// Called when a drag ends.
  void saved() => _save();
}

/// Lays [left], [middle] and [right] side by side with draggable handles between them.
class ResizablePanels extends StatelessWidget {
  const ResizablePanels({super.key, required this.sizes, required this.left, required this.middle, required this.right});

  final StudioSizes sizes;
  final Widget left;
  final Widget middle;
  final Widget right;

  static const handleWidth = 10.0;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: sizes,
      builder: (context, _) => LayoutBuilder(
        builder: (context, box) {
          final rightOn = sizes.rightOpen;
          // The side panels give way when the window is narrow, so the middle keeps its least width.
          final room = box.maxWidth - StudioSizes.middleMin - handleWidth * (rightOn ? 2 : 1);
          var l = sizes.left;
          var r = rightOn ? sizes.right : 0.0;
          if (l + r > room) {
            final f = (room / (l + r)).clamp(0.3, 1.0);
            l = (l * f).clamp(120.0, 1e9);
            r = rightOn ? (r * f).clamp(160.0, 1e9) : 0.0;
          }
          return Row(
            children: [
              SizedBox(key: const Key('panel-left'), width: l, child: left),
              _Handle(
                key: const Key('handle-left'),
                onDrag: (dx) => sizes.setLeft(sizes.left + dx),
                onEnd: sizes.saved,
              ),
              Expanded(child: KeyedSubtree(key: const Key('panel-middle'), child: middle)),
              if (rightOn) ...[
                _Handle(
                  key: const Key('handle-right'),
                  onDrag: (dx) => sizes.setRight(sizes.right - dx),
                  onEnd: sizes.saved,
                ),
                SizedBox(key: const Key('panel-right'), width: r, child: right),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _Handle extends StatefulWidget {
  const _Handle({super.key, required this.onDrag, required this.onEnd});

  final void Function(double dx) onDrag;
  final VoidCallback onEnd;

  @override
  State<_Handle> createState() => _HandleState();
}

class _HandleState extends State<_Handle> {
  bool _hot = false;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      onEnter: (_) => setState(() => _hot = true),
      onExit: (_) => setState(() => _hot = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (_) => setState(() => _hot = true),
        onHorizontalDragUpdate: (d) => widget.onDrag(d.delta.dx),
        onHorizontalDragEnd: (_) {
          setState(() => _hot = false);
          widget.onEnd();
        },
        child: SizedBox(
          width: ResizablePanels.handleWidth,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: _hot ? 3 : 1,
              color: _hot ? color : Colors.white12,
            ),
          ),
        ),
      ),
    );
  }
}
