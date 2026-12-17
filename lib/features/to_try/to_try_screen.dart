/// The "To try" page: each thing still to try, what to do and what should happen, with Works / Doesn't work / Skip. On a phone
/// the results can be copied to paste in a chat; on a TV ([tv]) everything is bigger, for the remote, and the marks go in the
/// TV's saved log.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/widgets/readable_width.dart';
import 'to_try.dart';

class ToTryScreen extends StatefulWidget {
  const ToTryScreen({super.key, this.tv = false, this.bundle});

  final bool tv;

  /// For tests.
  final AssetBundle? bundle;

  @override
  State<ToTryScreen> createState() => _ToTryScreenState();
}

class _ToTryScreenState extends State<ToTryScreen> {
  late final Future<List<TryGroup>> _groups = toTryList(bundle: widget.bundle);

  double get _big => widget.tv ? 1.5 : 1;

  Future<void> _broken(TryItem item) async {
    final before = toTryMarks.value[item.id];
    final note = await showDialog<String>(
      context: context,
      builder: (_) => _NoteDialog(start: before?.mark == TryMark.broken ? before!.note : '', tv: widget.tv),
    );
    if (note != null) await markToTry(item.id, TryNote(TryMark.broken, note.trim()));
  }

  Future<void> _copy(List<TryGroup> groups) async {
    await Clipboard.setData(ClipboardData(text: toTryResults(groups, toTryMarks.value)));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied. Paste it in the chat.')));
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<TryGroup>>(
      future: _groups,
      builder: (context, snap) {
        final groups = snap.data;
        return Scaffold(
          appBar: AppBar(
            title: Text('To try', style: widget.tv ? const TextStyle(fontSize: 34) : null),
            actions: [
              if (groups != null && !widget.tv)
                IconButton(key: const Key('try-copy'), tooltip: 'Copy results', icon: const Icon(Icons.copy_rounded), onPressed: () => unawaited(_copy(groups))),
            ],
          ),
          body: groups == null
              ? Center(child: snap.hasError ? const Text('The list could not be read.') : const CircularProgressIndicator())
              : ValueListenableBuilder<bool>(
                  valueListenable: toTryShown,
                  builder: (context, shown, _) => shown ? _list(groups) : _hidden(),
                ),
        );
      },
    );
  }

  /// On a TV the menu item is always there: the list itself waits until it is asked for.
  Widget _hidden() => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text("The app owner's list of new things to try on this TV and the phones.", textAlign: TextAlign.center, style: TextStyle(fontSize: 20 * _big)),
            const SizedBox(height: 20),
            FilledButton(key: const Key('try-show'), autofocus: true, onPressed: () => unawaited(setToTryShown(true)), child: Text('Show the list', style: TextStyle(fontSize: 18 * _big))),
          ]),
        ),
      );

  Widget _list(List<TryGroup> groups) {
    final theme = Theme.of(context);
    return ValueListenableBuilder<Map<String, TryNote>>(
      valueListenable: toTryMarks,
      builder: (context, marks, _) {
        bool done(TryItem i) => marks[i.id] != null && marks[i.id]!.mark != TryMark.broken;
        final left = toTryLeft(groups, marks);
        final finished = [for (final g in groups) ...g.items.where(done)];
        // A TV's own group first.
        final ordered = widget.tv ? [...groups.where((g) => g.key == 'tv'), ...groups.where((g) => g.key != 'tv')] : groups;
        return ReadableWidth(
          maxWidth: widget.tv ? 1100 : ReadableWidth.readable,
          child: ListView(
            key: const Key('try-list'),
            padding: EdgeInsets.all(16 * _big),
            children: [
              Text(
                left == 0 ? 'All tried. Thank you!' : '$left to try. Mark each one; Doesn\'t work lets you say what happened.',
                key: const Key('try-left'),
                style: theme.textTheme.bodyLarge?.copyWith(fontSize: (theme.textTheme.bodyLarge?.fontSize ?? 16) * _big),
              ),
              if (!widget.tv)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('Copy results (top right) gives the marks as text to paste in the chat.', style: theme.textTheme.bodySmall),
                ),
              for (final g in ordered)
                if (g.items.where((i) => !done(i)).toList() case final open when open.isNotEmpty) ...[
                  Padding(
                    padding: EdgeInsets.only(top: 20 * _big, bottom: 6),
                    child: Text(g.title, style: theme.textTheme.titleLarge?.copyWith(fontSize: (theme.textTheme.titleLarge?.fontSize ?? 22) * _big)),
                  ),
                  for (final i in open) _card(i, marks[i.id]),
                ],
              if (finished.isNotEmpty) ...[
                Padding(
                  padding: EdgeInsets.only(top: 24 * _big, bottom: 6),
                  child: Text('Done', style: theme.textTheme.titleLarge?.copyWith(fontSize: (theme.textTheme.titleLarge?.fontSize ?? 22) * _big)),
                ),
                for (final i in finished) _card(i, marks[i.id]),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _card(TryItem item, TryNote? mark) {
    final theme = Theme.of(context);
    final body = theme.textTheme.bodyMedium?.copyWith(fontSize: (theme.textTheme.bodyMedium?.fontSize ?? 14) * _big);
    final ring = WidgetStateProperty.resolveWith<BorderSide?>((s) => widget.tv && s.contains(WidgetState.focused) ? const BorderSide(color: Colors.white, width: 4) : null);
    Widget button(TryMark m, String label, IconData icon, VoidCallback onPressed) {
      final on = mark?.mark == m;
      final style = ButtonStyle(side: ring, textStyle: WidgetStatePropertyAll(TextStyle(fontSize: 14 * _big)));
      final key = Key('try-${item.id}-${m.name}');
      return on
          ? FilledButton.icon(key: key, style: style, onPressed: onPressed, icon: Icon(icon), label: Text(label))
          : OutlinedButton.icon(key: key, style: style, onPressed: onPressed, icon: Icon(icon), label: Text(label));
    }

    // Pressing the mark it has takes it away.
    void toggle(TryMark m) => unawaited(markToTry(item.id, mark?.mark == m ? null : TryNote(m)));
    return Card(
      key: Key('try-${item.id}'),
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: EdgeInsets.all(14 * _big),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(child: Text(item.doThis, style: body?.copyWith(fontWeight: FontWeight.w700))),
              if (item.version.isNotEmpty) Text(item.version, style: theme.textTheme.labelMedium?.copyWith(fontSize: 12 * _big)),
            ]),
            const SizedBox(height: 6),
            Text(item.see, style: body),
            if (mark != null && mark.note.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Note: ${mark.note}', key: Key('try-${item.id}-note'), style: body?.copyWith(fontStyle: FontStyle.italic, color: theme.colorScheme.error)),
              ),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              button(TryMark.works, 'Works', Icons.check_rounded, () => toggle(TryMark.works)),
              button(TryMark.broken, "Doesn't work", Icons.close_rounded, () => unawaited(_broken(item))),
              button(TryMark.skip, 'Skip', Icons.redo_rounded, () => toggle(TryMark.skip)),
            ]),
          ],
        ),
      ),
    );
  }
}

/// What happened, for Doesn't work (it may stay empty).
class _NoteDialog extends StatefulWidget {
  const _NoteDialog({required this.start, required this.tv});

  final String start;
  final bool tv;

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  late final _text = TextEditingController(text: widget.start);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text("Doesn't work"),
        content: TextField(
          key: const Key('try-note'),
          controller: _text,
          autofocus: !widget.tv,
          maxLines: 3,
          minLines: 1,
          decoration: const InputDecoration(hintText: 'What happened? (can stay empty)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(key: const Key('try-note-ok'), autofocus: widget.tv, onPressed: () => Navigator.of(context).pop(_text.text), child: const Text('Save')),
        ],
      );
}
