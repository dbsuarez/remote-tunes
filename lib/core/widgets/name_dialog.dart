import 'package:flutter/material.dart';

/// Asks for a name (a playlist, a category, a sound, a mix...): one text field and Cancel / Save. The text is let go only when the
/// dialog is gone. An empty name is not accepted. Gives the name, trimmed, or null when cancelled.
Future<String?> askName(
  BuildContext context, {
  required String title,
  String initial = '',
  String? hint = 'Playlist name',
  int maxLength = 60,
  bool selectAll = false,
  String saveLabel = 'Save',
  Key? fieldKey,
  Key? saveKey,
}) =>
    showDialog<String>(
      context: context,
      builder: (_) => NameDialog(title: title, initial: initial, hint: hint, maxLength: maxLength, selectAll: selectAll, saveLabel: saveLabel, fieldKey: fieldKey, saveKey: saveKey),
    );

/// The dialog of [askName], for a place that needs to show it its own way (a different `showDialog`).
class NameDialog extends StatefulWidget {
  const NameDialog({
    super.key,
    required this.title,
    this.initial = '',
    this.hint = 'Playlist name',
    this.maxLength = 60,
    this.selectAll = false,
    this.saveLabel = 'Save',
    this.fieldKey,
    this.saveKey,
  });

  final String title;
  final String initial;
  final String? hint;
  final int maxLength;
  final bool selectAll;
  final String saveLabel;
  final Key? fieldKey;
  final Key? saveKey;

  @override
  State<NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<NameDialog> {
  late final TextEditingController _field = TextEditingController(text: widget.initial)
    ..selection = widget.selectAll ? TextSelection(baseOffset: 0, extentOffset: widget.initial.length) : TextSelection.collapsed(offset: widget.initial.length);

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _save() {
    final name = _field.text.trim();
    if (name.isNotEmpty) Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: TextField(
          key: widget.fieldKey,
          controller: _field,
          autofocus: true,
          maxLength: widget.maxLength,
          textCapitalization: TextCapitalization.sentences,
          decoration: widget.hint == null ? null : InputDecoration(hintText: widget.hint),
          onSubmitted: (_) => _save(),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(key: widget.saveKey, onPressed: _save, child: Text(widget.saveLabel)),
        ],
      );
}
