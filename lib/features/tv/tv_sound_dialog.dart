/// The TV's sound settings, for the remote: each row steps through its choices (OK or Right: the next, Left: the one before),
/// the help of the row in focus underneath with what to try, "Try it", and the suggested values or the ones from before.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'tv_sound.dart';

Future<void> showTvSoundSettings(BuildContext context, TvSoundControl control) => showDialog<void>(
      context: context,
      builder: (_) => TvSoundDialog(control: control),
    );

class TvSoundDialog extends StatefulWidget {
  const TvSoundDialog({super.key, required this.control});

  final TvSoundControl control;

  @override
  State<TvSoundDialog> createState() => _TvSoundDialogState();
}

class _TvSoundDialogState extends State<TvSoundDialog> {
  String _focus = TvSound.items.first.name;
  String? _said;

  @override
  void dispose() {
    unawaited(widget.control.stopTry());
    super.dispose();
  }

  Future<void> _step(TvSoundItem item, int by) async {
    final now = tvSound.value.valueOf(item.name);
    final at = item.choices.indexWhere((c) => c.$1 == now);
    final next = item.choices[(at + by) % item.choices.length];
    await widget.control.set(item.name, next.$1);
    if (mounted) setState(() => _said = null);
  }

  Future<void> _try() async {
    final said = await widget.control.tryIt();
    if (mounted) setState(() => _said = said ?? 'Playing a busy part on the TV. Listen for crackles.');
  }

  Future<void> _all(String which) async {
    await widget.control.set(which, null);
    if (mounted) setState(() => _said = which == 'suggested' ? 'The suggested values are set. Try it.' : 'Back as before (1.0.153).');
  }

  Widget _button(Key key, String text, VoidCallback onPressed, {bool filled = false}) {
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(0, 60)),
      side: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.focused) ? const BorderSide(color: Colors.white, width: 4) : null),
    );
    final label = Text(text, style: const TextStyle(fontSize: 22));
    return filled
        ? FilledButton(key: key, style: style, onPressed: onPressed, child: label)
        : FilledButton.tonal(key: key, style: style, onPressed: onPressed, child: label);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TvSound>(
      valueListenable: tvSound,
      builder: (context, s, _) {
        final focused = TvSound.items.where((i) => i.name == _focus).firstOrNull;
        return AlertDialog(
          title: const Text('Sound settings', style: TextStyle(fontSize: 32)),
          content: SizedBox(
            width: 760,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('For music that crackles on this TV. A change is used at once, or from the next song when one is on.',
                      style: TextStyle(fontSize: 20)),
                  const SizedBox(height: 8),
                  for (final (n, item) in TvSound.items.indexed) _row(item, s, autofocus: n == 0),
                  const SizedBox(height: 8),
                  Container(
                    key: const Key('tvs-help'),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(12)),
                    child: Text(focused?.help ?? '', style: const TextStyle(fontSize: 20)),
                  ),
                  const SizedBox(height: 6),
                  Text('The music now comes about ${s.lagMs} ms after it is made; the words wait for it.',
                      key: const Key('tvs-lag'), style: const TextStyle(fontSize: 18, color: Colors.white70)),
                  if (_said case final said?) Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(said, key: const Key('tvs-said'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            _button(const Key('tvs-try'), 'Try it', () => unawaited(_try()), filled: true),
            _button(const Key('tvs-stop'), 'Stop', () => unawaited(widget.control.stopTry())),
            _button(const Key('tvs-suggested'), 'Suggested values', () => unawaited(_all('suggested'))),
            _button(const Key('tvs-before'), 'As before', () => unawaited(_all('before'))),
            _button(const Key('tvs-close'), 'Close', () => Navigator.of(context).pop()),
          ],
        );
      },
    );
  }

  Widget _row(TvSoundItem item, TvSound s, {bool autofocus = false}) {
    final now = s.valueOf(item.name);
    final shown = item.choices.where((c) => c.$1 == now).firstOrNull?.$2 ?? '$now';
    final suggested = TvSound.suggested.valueOf(item.name) == now;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Focus(
        // Left: the choice before (OK and Right: the next).
        onKeyEvent: (_, e) {
          if (e is! KeyDownEvent) return KeyEventResult.ignored;
          if (e.logicalKey == LogicalKeyboardKey.arrowLeft) {
            unawaited(_step(item, -1));
            return KeyEventResult.handled;
          }
          if (e.logicalKey == LogicalKeyboardKey.arrowRight) {
            unawaited(_step(item, 1));
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        onFocusChange: (on) {
          if (on) setState(() => _focus = item.name);
        },
        skipTraversal: true,
        child: FilledButton.tonal(
          key: Key('tvs-${item.name}'),
          autofocus: autofocus,
          onPressed: () => unawaited(_step(item, 1)),
          style: ButtonStyle(
            minimumSize: const WidgetStatePropertyAll(Size(0, 60)),
            side: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.focused) ? const BorderSide(color: Colors.white, width: 4) : null),
          ),
          child: Row(children: [
            Expanded(child: Text(item.label, style: const TextStyle(fontSize: 22))),
            Text('‹  $shown  ›', key: Key('tvs-${item.name}-value'), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            SizedBox(width: 130, child: Text(suggested ? '  suggested' : '', style: const TextStyle(fontSize: 16, color: Colors.white70))),
          ]),
        ),
      ),
    );
  }
}
