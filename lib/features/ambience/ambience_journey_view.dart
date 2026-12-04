/// The Journeys page: a card for each journey with its five stages, a Play or Stop button, and while one
/// plays, where it is and what the beat, the loudness and the background layer are doing now.
library;

import 'package:flutter/material.dart';

import 'ambience_icons.dart';
import 'ambience_journey.dart';
import 'ambience_models.dart';

/// "0–2 min", "2–10 min", "12.5–15 min".
String _range(double from, double to) {
  String n(double v) => v.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
  return '${n(from)}–${n(to)} min';
}

String _clock(double seconds) {
  final s = seconds.round().clamp(0, 1 << 30);
  final m = s ~/ 60;
  return '$m:${(s % 60).toString().padLeft(2, '0')}';
}

/// How the background layer behaves in a stage, in words.
String _ambientWords(JourneyStage s, String name) {
  final (from, to) = s.ambient;
  if (from == 0 && to == 0) return '$name is off';
  if (from < to) return '$name fades in';
  if (from > to) return '$name fades out';
  return '$name is fully in';
}

String _ramp(String what, (double, double) v, String Function(double) show) =>
    v.$1 == v.$2 ? '$what holds at ${show(v.$1)}' : '$what ramps ${show(v.$1)} → ${show(v.$2)}';

/// Where each stage starts, in minutes.
List<double> stageStarts(Journey j) {
  final out = <double>[];
  var at = 0.0;
  for (final s in j.stages) {
    out.add(at);
    at += s.minutes;
  }
  return out;
}

class JourneyPage extends StatelessWidget {
  const JourneyPage({
    super.key,
    required this.state,
    required this.onPlay,
    required this.onStop,
    required this.onTone,
    this.enabled = true,
  });

  final AmbienceState state;
  final Future<void> Function(String id) onPlay;
  final Future<void> Function(String id) onStop;
  final Future<void> Function(JourneyTone tone) onTone;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      key: const PageStorageKey('amb-list-journeys'),
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Text(
            'A session that builds, peaks and eases off. The beat, the loudness and the sound underneath change by '
            'themselves, in five stages.',
            style: theme.textTheme.bodyMedium?.copyWith(color: Colors.white70),
          ),
        ),
        _ToneSwitch(tone: state.journeyTone, onTone: enabled ? onTone : null),
        const SizedBox(height: 8),
        for (final j in journeys) _JourneyCard(journey: j, state: state, onPlay: onPlay, onStop: onStop, enabled: enabled),
      ],
    );
  }
}

class _ToneSwitch extends StatelessWidget {
  const _ToneSwitch({required this.tone, required this.onTone});

  final JourneyTone tone;
  final Future<void> Function(JourneyTone tone)? onTone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: Colors.white.withValues(alpha: 0.12),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Tone', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            SegmentedButton<JourneyTone>(
              key: const Key('journey-tone'),
              showSelectedIcon: false,
              segments: [
                for (final t in JourneyTone.values)
                  ButtonSegment(value: t, label: Text(t.short, key: Key('journey-tone-${t.name}'))),
              ],
              selected: {tone},
              onSelectionChanged: onTone == null ? null : (s) => onTone!(s.first),
            ),
            const SizedBox(height: 6),
            Text(
              tone == JourneyTone.binaural
                  ? 'Binaural needs stereo headphones: each ear gets its own tone, and the beat is the difference.'
                  : 'Isochronic is one tone that pulses, so it also works on the speaker.',
              key: const Key('journey-tone-note'),
              style: theme.textTheme.bodySmall?.copyWith(color: Colors.white70),
            ),
          ],
        ),
      ),
    );
  }
}

class _JourneyCard extends StatelessWidget {
  const _JourneyCard({required this.journey, required this.state, required this.onPlay, required this.onStop, required this.enabled});

  final Journey journey;
  final AmbienceState state;
  final Future<void> Function(String id) onPlay;
  final Future<void> Function(String id) onStop;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final j = journey;
    final on = state.active.containsKey(j.id);
    final making = state.preparing[j.id];
    final sound = state.sound(j.id);
    // Where it is: the whole of it minus what is left (not started yet: the start).
    final elapsed = on ? (j.totalSeconds - (state.onceLeft ?? j.totalSeconds)).clamp(0.0, j.totalSeconds).toDouble() : null;
    final here = elapsed == null ? null : j.at(elapsed);
    return Card(
      key: Key('journey-card-${j.id}'),
      color: Colors.white.withValues(alpha: on ? 0.22 : 0.12),
      margin: const EdgeInsets.only(top: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (sound != null) AmbiencePicture(ambienceIconName(sound), size: 30, color: Colors.white),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(j.name, style: theme.textTheme.titleMedium),
                      Text(
                        '${j.totalMinutes} min · ${j.arc}${j.ambientName == null ? '' : ' · ${j.ambientName}'}',
                        key: Key('journey-summary-${j.id}'),
                        style: theme.textTheme.bodySmall?.copyWith(color: Colors.white70),
                      ),
                    ],
                  ),
                ),
                if (on)
                  OutlinedButton(key: Key('journey-stop-${j.id}'), onPressed: enabled ? () => onStop(j.id) : null, child: const Text('Stop'))
                else
                  FilledButton(
                    key: Key('journey-play-${j.id}'),
                    onPressed: enabled && making == null ? () => onPlay(j.id) : null,
                    child: const Text('Play'),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 10),
              child: Text(j.blurb, style: theme.textTheme.bodySmall?.copyWith(color: Colors.white70)),
            ),
            _Stepper(journey: j, current: here?.index),
            if (making != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LinearProgressIndicator(key: Key('journey-making-${j.id}'), value: making > 0 ? making : null),
                    const SizedBox(height: 4),
                    Text('Making the sound… ${(making * 100).round()}% (the first time only)', style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
            if (elapsed != null && here != null) _Now(journey: j, elapsed: elapsed, index: here.index),
          ],
        ),
      ),
    );
  }
}

/// The five stages as dots on a line; the one it is in is lit. Tap a stage for what happens in it.
class _Stepper extends StatelessWidget {
  const _Stepper({required this.journey, this.current});

  final Journey journey;
  final int? current;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cur = current;
    return Row(
      children: [
        for (final (i, s) in journey.stages.indexed)
          Expanded(
            child: InkWell(
              key: Key('journey-phase-${journey.id}-$i'),
              borderRadius: BorderRadius.circular(8),
              onTap: () => showJourneyStage(context, journey, i),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(child: Container(height: 2, color: i == 0 ? Colors.transparent : Colors.white38)),
                        Container(
                          width: i == current ? 16 : 10,
                          height: i == current ? 16 : 10,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: cur != null && i <= cur ? Colors.white : Colors.transparent,
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                        ),
                        Expanded(child: Container(height: 2, color: i == journey.stages.length - 1 ? Colors.transparent : Colors.white38)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      s.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: i == current ? Colors.white : Colors.white70,
                        fontWeight: i == current ? FontWeight.bold : FontWeight.normal,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// What it is doing now.
class _Now extends StatelessWidget {
  const _Now({required this.journey, required this.elapsed, required this.index});

  final Journey journey;
  final double elapsed;
  final int index;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final j = journey;
    final stage = j.stages[index];
    final start = stageStarts(j)[index];
    final beat = j.beatAt(elapsed), volume = j.volumeAt(elapsed), layer = j.ambientAt(elapsed);
    final ramping = stage.beat.$1 != stage.beat.$2;
    return Padding(
      key: Key('journey-now-${j.id}'),
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Currently: ${stage.name} (${_range(start, start + stage.minutes)})', style: theme.textTheme.titleSmall),
          const SizedBox(height: 6),
          LinearProgressIndicator(value: (elapsed / j.totalSeconds).clamp(0.0, 1.0)),
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(_clock(elapsed), style: theme.textTheme.labelSmall),
                Text(_clock(j.totalSeconds), style: theme.textTheme.labelSmall),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text('Beat: ${hertz(double.parse(beat.toStringAsFixed(1)))}${ramping ? ' (ramping)' : ''}', key: const Key('journey-beat')),
          Text('Volume: ${volume.toStringAsFixed(2)}${stage.volume.$1 != stage.volume.$2 ? ' (ramping)' : ''}', key: const Key('journey-volume')),
          if (j.ambientName != null)
            Text(
              '${j.ambientName}: ${layer < 0.05 ? 'not yet' : (layer > 0.95 ? 'fully in' : '${(layer * 100).round()}%')}',
              key: const Key('journey-ambient'),
            ),
        ],
      ),
    );
  }
}

/// What happens in one stage, and why.
Future<void> showJourneyStage(BuildContext context, Journey journey, int index) {
  final s = journey.stages[index];
  final start = stageStarts(journey)[index];
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const Key('journey-stage-dialog'),
      title: Text('${s.name} (${_range(start, start + s.minutes)})'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_ramp('Beat', s.beat, hertz)),
          Text(_ramp('Volume', s.volume, (v) => v.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), ''))),
          if (journey.ambientName != null) Text(_ambientWords(s, journey.ambientName!)),
          const SizedBox(height: 12),
          Text(s.purpose),
        ],
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
    ),
  );
}
