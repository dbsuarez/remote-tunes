/// Party settings > Party texts: every word the party shows and says, each in its own box, saved to
/// RemoteTunes/Texts/party_texts.txt (which goes to the TV and other phones with the other extras).
library;

import 'dart:io';

import 'package:flutter/material.dart';

import 'party_texts.dart';

class PartyTextsScreen extends StatefulWidget {
  const PartyTextsScreen({super.key, this.path = partyTextsFile});

  final String path;

  @override
  State<PartyTextsScreen> createState() => _PartyTextsScreenState();
}

class _PartyTextsScreenState extends State<PartyTextsScreen> {
  final _boxes = {for (final (k, v, _) in partyTextDefaults) k: TextEditingController(text: v)};
  bool _loaded = false, _changed = false, _saving = false;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    var own = <String, String>{};
    try {
      final f = File(widget.path);
      if (await f.exists()) own = parsePartyTexts(await f.readAsString());
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      for (final e in own.entries) {
        _boxes[e.key]?.text = e.value;
      }
      _loaded = true;
    });
  }

  @override
  void dispose() {
    for (final c in _boxes.values) {
      c.dispose();
    }
    super.dispose();
  }

  String _builtIn(String key) => partyTextDefaults.firstWhere((d) => d.$1 == key).$2;

  Future<void> _save() async {
    setState(() => _saving = true);
    final own = {
      for (final e in _boxes.entries)
        if (e.value.text.trim().isNotEmpty && e.value.text.trim() != _builtIn(e.key)) e.key: e.value.text.trim(),
    };
    String said;
    try {
      final f = File(widget.path);
      await f.parent.create(recursive: true);
      await f.writeAsString(partyTextsContent(own));
      await loadPartyTexts(path: widget.path);
      said = own.isEmpty ? 'Saved: all the built-in texts.' : 'Saved: ${own.length} of your own. The party uses them now.';
      _changed = false;
    } catch (e) {
      said = 'Could not save ${widget.path}: $e';
    }
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(said)));
  }

  Future<bool> _leave() async {
    if (!_changed) return true;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Leave without saving?'),
        content: const Text('The texts you changed are not saved.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Stay')),
          TextButton(key: const Key('pt-leave'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Leave')),
        ],
      ),
    );
    return go ?? false;
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_changed,
    onPopInvokedWithResult: (popped, _) async {
      if (popped) return;
      if (await _leave() && context.mounted) {
        _changed = false;
        Navigator.pop(context);
      }
    },
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Party texts'),
        actions: [
          TextButton(key: const Key('pt-save'), onPressed: !_loaded || _saving ? null : _save, child: const Text('Save')),
        ],
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                Text(
                  'What the party shows and says. Keep the {words in braces}: the app puts the name, the number or the '
                  'title there. A box left empty uses the built-in text. Saved in RemoteTunes/Texts, so a TV or phone '
                  'that gets the extras gets these too.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                for (final (k, v, where) in partyTextDefaults)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: ValueListenableBuilder(
                      valueListenable: _boxes[k]!,
                      builder: (_, value, __) => TextField(
                        key: Key('pt-$k'),
                        controller: _boxes[k],
                        onChanged: (_) => _changed = true,
                        decoration: InputDecoration(
                          labelText: where,
                          helperText: value.text.trim() == v || value.text.trim().isEmpty ? null : 'Built-in: $v',
                          border: const OutlineInputBorder(),
                          suffixIcon: value.text.trim() == v
                              ? null
                              : IconButton(
                                  key: Key('pt-reset-$k'),
                                  tooltip: 'Back to the built-in text',
                                  icon: const Icon(Icons.undo_rounded),
                                  onPressed: () {
                                    _boxes[k]!.text = v;
                                    _changed = true;
                                  },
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
