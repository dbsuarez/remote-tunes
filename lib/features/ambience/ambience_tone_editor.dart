import 'package:flutter/material.dart';

import 'ambience_tones.dart';

/// What was chosen for a custom tone.
typedef ToneChoice = ({String name, ToneSpec spec, bool play});

/// Makes or changes a tone of the owner's own. Null if cancelled.
Future<ToneChoice?> showToneEditor(BuildContext context, {String? name, ToneSpec spec = const ToneSpec()}) =>
    Navigator.of(context).push<ToneChoice>(MaterialPageRoute(builder: (_) => _ToneEditor(name: name, spec: spec)));

class _ToneEditor extends StatefulWidget {
  const _ToneEditor({required this.name, required this.spec});

  /// Null for a new tone.
  final String? name;
  final ToneSpec spec;

  @override
  State<_ToneEditor> createState() => _ToneEditorState();
}

class _ToneEditorState extends State<_ToneEditor> {
  late final _name = TextEditingController(text: widget.name ?? '');
  late ToneSpec _spec = widget.spec.tidy;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save({required bool play}) {
    final typed = _name.text.trim();
    // Without a name it is called by what it is.
    final name = typed.isNotEmpty
        ? typed
        : '${_spec.kind.label} ${_spec.carrier.toStringAsFixed(0)} Hz';
    Navigator.pop<ToneChoice>(context, (name: name, spec: _spec, play: play));
  }

  /// A slider with a button each side for exact steps.
  Widget _value(String key, String label, double value, double low, double high, double step, ValueChanged<double> set) {
    final shown = value.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$label: $shown Hz', key: Key('$key-value')),
        Row(
          children: [
            IconButton(
                key: Key('$key-less'),
                tooltip: 'Lower',
                icon: const Icon(Icons.remove_rounded),
                onPressed: value <= low ? null : () => set(value - step)),
            Expanded(
              child: Slider(
                key: Key(key),
                min: low,
                max: high,
                value: value.clamp(low, high),
                semanticFormatterCallback: (v) => '$label ${v.round()} hertz',
                onChanged: set,
              ),
            ),
            IconButton(
                key: Key('$key-more'),
                tooltip: 'Higher',
                icon: const Icon(Icons.add_rounded),
                onPressed: value >= high ? null : () => set(value + step)),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pulsing = _spec.kind != ToneKind.pure;
    return Scaffold(
      appBar: AppBar(title: Text(widget.name == null ? 'New tone' : 'Change the tone')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              key: const Key('tone-name'),
              controller: _name,
              maxLength: 30,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Name', counterText: ''),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              children: [
                for (final kind in ToneKind.values)
                  ChoiceChip(
                    key: Key('tone-kind-${kind.name}'),
                    label: Text(kind.label),
                    selected: _spec.kind == kind,
                    onSelected: (_) => setState(() => _spec = _spec.copyWith(kind: kind)),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            _value('tone-carrier', 'Pitch', _spec.carrier, ToneSpec.lowest, ToneSpec.highest, 1,
                (v) => setState(() => _spec = _spec.copyWith(carrier: v))),
            if (pulsing)
              _value(
                  'tone-rate',
                  _spec.kind == ToneKind.binaural ? 'Beat between the ears' : 'Pulses a second',
                  _spec.rate,
                  ToneSpec.slowest,
                  ToneSpec.fastest(_spec.kind),
                  0.5,
                  (v) => setState(() => _spec = _spec.copyWith(rate: v))),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final wave in ToneWave.values)
                  ChoiceChip(
                    key: Key('tone-wave-${wave.name}'),
                    label: Text(wave.label),
                    selected: _spec.wave == wave,
                    onSelected: (_) => setState(() => _spec = _spec.copyWith(wave: wave)),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text(_spec.describe, key: const Key('tone-describe'), style: theme.textTheme.bodyMedium),
            const SizedBox(height: 4),
            Text('You hear a change after saving.', style: theme.textTheme.bodySmall),
            const SizedBox(height: 24),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 12,
              runSpacing: 8,
              children: [
                OutlinedButton(key: const Key('tone-save'), onPressed: () => _save(play: false), child: const Text('Save')),
                FilledButton.icon(
                    key: const Key('tone-play'),
                    onPressed: () => _save(play: true),
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('Save and play')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
