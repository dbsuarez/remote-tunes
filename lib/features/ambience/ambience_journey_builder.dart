/// Making a journey of your own: a name, how long, the five stages (tap one to set its beat, loudness and the
/// sound underneath at its start and its end), and the sound that fades in and out under it.
library;

import 'package:flutter/material.dart';

import 'ambience_journey.dart';
import 'ambience_journey_goals.dart';
import 'ambience_journey_view.dart';
import 'ambience_models.dart';
import '../../core/plain_error.dart';

/// How the minutes of a new journey are shared between the five stages (as in Build).
const _shares = [2.0, 8.0, 10.0, 5.0, 5.0];

/// A journey that starts as a copy of Build, [minutes] long.
Journey newJourney(String id, {double minutes = 30}) {
  final build = journeys.first;
  return Journey(
    id: id,
    name: 'My journey',
    blurb: '',
    stages: [
      for (final (i, s) in build.stages.indexed)
        JourneyStage(name: s.name, minutes: minutes * _shares[i] / 30, beat: s.beat, volume: s.volume, ambient: s.ambient, purpose: s.purpose),
    ],
  );
}

/// The same journey stretched or squeezed to [minutes] in all, each stage keeping its share.
Journey withMinutes(Journey j, double minutes) {
  final now = j.totalSeconds / 60;
  if (now <= 0) return j;
  return Journey(
    id: j.id,
    name: j.name,
    blurb: j.blurb,
    ambientSoundId: j.ambientSoundId,
    ambientName: j.ambientName,
    stages: [
      for (final s in j.stages)
        JourneyStage(name: s.name, minutes: s.minutes * minutes / now, beat: s.beat, volume: s.volume, ambient: s.ambient, purpose: s.purpose),
    ],
  );
}

/// This journey with the sound underneath it set.
extension JourneyAmbient on Journey {
  Journey copyWithAmbient(String? id, String? name) =>
      Journey(id: this.id, name: this.name, blurb: blurb, stages: stages, ambientSoundId: id, ambientName: name);
}

/// One stage changed, and the stages next to it made to meet it: where one ends the next begins, so nothing jumps.
Journey withStage(Journey j, int index, JourneyStage stage) {
  final stages = [...j.stages];
  stages[index] = stage;
  JourneyStage meet(JourneyStage s, {(double, double)? beat, (double, double)? volume, (double, double)? ambient}) => JourneyStage(
      name: s.name, minutes: s.minutes, beat: beat ?? s.beat, volume: volume ?? s.volume, ambient: ambient ?? s.ambient, purpose: s.purpose);
  if (index > 0) {
    final p = stages[index - 1];
    stages[index - 1] = meet(p,
        beat: (p.beat.$1, stage.beat.$1), volume: (p.volume.$1, stage.volume.$1), ambient: (p.ambient.$1, stage.ambient.$1));
  }
  if (index < stages.length - 1) {
    final n = stages[index + 1];
    stages[index + 1] = meet(n,
        beat: (stage.beat.$2, n.beat.$2), volume: (stage.volume.$2, n.volume.$2), ambient: (stage.ambient.$2, n.ambient.$2));
  }
  return Journey(id: j.id, name: j.name, blurb: j.blurb, stages: stages, ambientSoundId: j.ambientSoundId, ambientName: j.ambientName);
}

class JourneyBuilderScreen extends StatefulWidget {
  const JourneyBuilderScreen(
      {super.key, required this.start, required this.ambientChoices, this.isNew = true, this.musicOffered = false, this.controls});

  /// What plays the preview (null: no preview button).
  final AmbienceControls? controls;

  /// The player has a song, so *Music* can be put under the journey.
  final bool musicOffered;

  final Journey start;

  /// The sounds that can be put underneath.
  final List<AmbienceSound> ambientChoices;
  final bool isNew;

  @override
  State<JourneyBuilderScreen> createState() => _JourneyBuilderScreenState();
}

class _JourneyBuilderScreenState extends State<JourneyBuilderScreen> {
  late Journey _journey = widget.start;
  String? _goal;
  late final _name = TextEditingController(text: widget.start.name);

  @override
  void dispose() {
    _name.dispose();
    // A preview that is still playing stops with the builder.
    final controls = widget.controls;
    if (controls != null && controls.state.active.containsKey(journeyPreviewId)) {
      controls.stopPreview().catchError((Object _) {});
    }
    super.dispose();
  }

  Future<void> _preview(AmbienceControls controls) async {
    try {
      if (controls.state.active.containsKey(journeyPreviewId)) {
        await controls.stopPreview();
      } else {
        await controls.previewJourney(withMinutes(_result, journeyPreviewMinutes));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(plainMessage(e))));
    }
  }

  /// What can be put under the tone: nothing, the song in the player, and the sounds A to Z.
  List<AmbienceSound> get _choices {
    final sorted = [...widget.ambientChoices]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return [
      if (widget.musicOffered || _journey.ambientSoundId == journeyMusicId)
        const AmbienceSound(id: journeyMusicId, name: 'Music', category: ambienceJourneyCategory, available: true),
      ...sorted,
    ];
  }

  Journey get _result {
    final choice = _choices.where((s) => s.id == _journey.ambientSoundId).firstOrNull;
    final name = _name.text.trim();
    return Journey(
      id: _journey.id,
      name: name.isEmpty ? 'My journey' : name,
      blurb: _journey.blurb,
      stages: _journey.stages,
      ambientSoundId: choice?.id,
      ambientName: choice?.name,
    );
  }

  /// Shapes the journey as a feeling, keeping its length, its name if it was changed, and the sound underneath if one was chosen.
  void _useGoal(JourneyGoal goal) {
    final minutes = (_journey.totalSeconds / 60).clamp(5.0, journeyLongestMinutes).toDouble();
    final chosen = _choices.where((s) => s.id == _journey.ambientSoundId).firstOrNull;
    // A sound that suits the feeling, if it can be played and none was chosen.
    final suits = goal.underneath == null ? null : widget.ambientChoices.where((s) => s.id == goal.underneath).firstOrNull;
    final under = chosen ?? suits;
    final typed = _name.text.trim();
    final stillNamedByGoal = typed.isEmpty || typed == 'My journey' || journeyGoals.any((g) => g.name == typed);
    setState(() {
      _goal = goal.id;
      _journey = journeyForGoal(_journey.id, goal, minutes: minutes, underneathId: under?.id, underneathName: under?.name);
      if (stillNamedByGoal) _name.text = goal.name;
    });
  }

  Future<void> _editStage(int i) async {
    final changed = await showModalBottomSheet<JourneyStage>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _StageSheet(
        stage: _journey.stages[i],
        start: stageStarts(_journey)[i],
        hasAmbient: _journey.ambientSoundId != null,
      ),
    );
    if (changed != null) setState(() => _journey = withStage(_journey, i, changed));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final minutes = (_journey.totalSeconds / 60).clamp(5.0, journeyLongestMinutes).toDouble();
    final j = _result;
    return Scaffold(
      appBar: AppBar(title: Text(widget.isNew ? 'New journey' : 'Edit journey')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              key: const Key('jb-name'),
              controller: _name,
              maxLength: journeyNameLength,
              decoration: const InputDecoration(labelText: 'Name', border: OutlineInputBorder()),
              onChanged: (_) => setState(() {}),
            ),
            Text('Start from a feeling', style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Text(
              'Tap one to shape the five stages for you, then change anything below. These are only sound shapes; they do not promise any effect.',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final g in journeyGoals)
                  ChoiceChip(
                    key: Key('jb-goal-${g.id}'),
                    label: Text(g.name),
                    tooltip: '${g.blurb} (${g.arc})',
                    selected: _goal == g.id,
                    onSelected: (_) => _useGoal(g),
                  ),
              ],
            ),
            if (_goal != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  () {
                    final g = journeyGoals.firstWhere((g) => g.id == _goal);
                    return '${g.blurb} (${g.arc})';
                  }(),
                  key: const Key('jb-goal-note'),
                  style: theme.textTheme.bodySmall,
                ),
              ),
            const SizedBox(height: 12),
            Text('How long: ${minutes.round()} min', key: const Key('jb-duration-text'), style: theme.textTheme.titleSmall),
            Slider(
              key: const Key('jb-duration'),
              value: minutes,
              min: 5,
              max: journeyLongestMinutes,
              divisions: 11,
              label: '${minutes.round()} min',
              onChanged: (v) => setState(() => _journey = withMinutes(_journey, v.roundToDouble())),
            ),
            const SizedBox(height: 8),
            Text('Under the tone', style: theme.textTheme.titleSmall),
            DropdownButton<String?>(
              key: const Key('jb-ambient'),
              isExpanded: true,
              value: _choices.any((s) => s.id == _journey.ambientSoundId) ? _journey.ambientSoundId : null,
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('Nothing')),
                for (final s in _choices)
                  DropdownMenuItem<String?>(
                    value: s.id,
                    child: Text(s.id == journeyMusicId ? 'Music (the song in the player)' : s.name),
                  ),
              ],
              onChanged: (id) => setState(() {
                final choice = _choices.where((s) => s.id == id).firstOrNull;
                _journey = Journey(
                    id: _journey.id, name: _journey.name, blurb: _journey.blurb, stages: _journey.stages, ambientSoundId: choice?.id, ambientName: choice?.name);
              }),
            ),
            const SizedBox(height: 16),
            Text('The five stages: tap one to change it', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            JourneyStepper(journey: j, onStage: _editStage, light: false),
            const SizedBox(height: 16),
            Text(
              '${j.totalMinutes} min · ${j.arc}${j.ambientName == null ? '' : ' · ${j.ambientName}'}',
              key: const Key('jb-summary'),
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'Where one stage ends the next begins, so the sound never jumps.',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            if (widget.controls case final controls?) ...[
              const SizedBox(height: 16),
              ListenableBuilder(
                listenable: controls,
                builder: (context, _) {
                  final playing = controls.state.active.containsKey(journeyPreviewId);
                  final making = controls.state.preparing.containsKey(journeyPreviewId);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      OutlinedButton.icon(
                        key: const Key('jb-preview'),
                        onPressed: making ? null : () => _preview(controls),
                        icon: Icon(playing ? Icons.stop_rounded : Icons.play_arrow_rounded),
                        label: Text(playing ? 'Stop the preview' : 'Preview'),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        playing
                            ? 'Playing the five stages squeezed into about a minute and a half.'
                            : 'Plays a short version, the five stages squeezed into about a minute and a half, with the tone and the sound underneath you chose.',
                        key: const Key('jb-preview-note'),
                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ],
                  );
                },
              ),
            ],
            const SizedBox(height: 20),
            FilledButton(
              key: const Key('jb-save'),
              onPressed: () async {
                final controls = widget.controls;
                if (controls != null && controls.state.active.containsKey(journeyPreviewId)) {
                  await controls.stopPreview().catchError((Object _) {});
                }
                if (context.mounted) Navigator.pop(context, _result);
              },
              child: const Text('Save journey'),
            ),
          ],
        ),
      ),
    );
  }
}

/// The settings of one stage.
class _StageSheet extends StatefulWidget {
  const _StageSheet({required this.stage, required this.start, required this.hasAmbient});

  final JourneyStage stage;
  final double start;
  final bool hasAmbient;

  @override
  State<_StageSheet> createState() => _StageSheetState();
}

class _StageSheetState extends State<_StageSheet> {
  late var _beat = widget.stage.beat;
  late var _volume = widget.stage.volume;
  late var _ambient = widget.stage.ambient;

  JourneyStage get _stage => JourneyStage(
      name: widget.stage.name, minutes: widget.stage.minutes, beat: _beat, volume: _volume, ambient: _ambient, purpose: widget.stage.purpose);

  Widget _slider(String key, String label, double value, double min, double max, int divisions, String Function(double) show, ValueChanged<double> onChanged) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$label: ${show(value)}', key: Key('$key-text')),
        Slider(key: Key(key), value: value.clamp(min, max), min: min, max: max, divisions: divisions, onChanged: onChanged),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    String vol(double v) => v.toStringAsFixed(2);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${widget.stage.name} (${_rangeText(widget.start, widget.start + widget.stage.minutes)})', style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(widget.stage.purpose, style: theme.textTheme.bodySmall),
              const SizedBox(height: 12),
              _slider('jb-beat-from', 'Beat at the start', _beat.$1, journeyLowestBeat, journeyHighestBeat, 39, (v) => '${hertz(v)} · ${beatWord(v)}', (v) => setState(() => _beat = (v, _beat.$2))),
              _slider('jb-beat-to', 'Beat at the end', _beat.$2, journeyLowestBeat, journeyHighestBeat, 39, (v) => '${hertz(v)} · ${beatWord(v)}', (v) => setState(() => _beat = (_beat.$1, v))),
              _slider('jb-vol-from', 'Volume at the start', _volume.$1, 0, journeyLoudest, 10, vol, (v) => setState(() => _volume = (v, _volume.$2))),
              _slider('jb-vol-to', 'Volume at the end', _volume.$2, 0, journeyLoudest, 10, vol, (v) => setState(() => _volume = (_volume.$1, v))),
              if (widget.hasAmbient) ...[
                _slider('jb-amb-from', 'Sound underneath at the start', _ambient.$1, 0, 1, 10, (v) => '${(v * 100).round()}%', (v) => setState(() => _ambient = (v, _ambient.$2))),
                _slider('jb-amb-to', 'Sound underneath at the end', _ambient.$2, 0, 1, 10, (v) => '${(v * 100).round()}%', (v) => setState(() => _ambient = (_ambient.$1, v))),
              ],
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                  const SizedBox(width: 8),
                  FilledButton(key: const Key('jb-stage-done'), onPressed: () => Navigator.pop(context, _stage), child: const Text('Done')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _rangeText(double from, double to) {
  String n(double v) => v.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
  return '${n(from)}–${n(to)} min';
}
