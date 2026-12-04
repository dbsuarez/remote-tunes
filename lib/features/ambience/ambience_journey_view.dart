/// The Journeys page: a card for each journey with its five stages, a Play or Stop button, and while one
/// plays, where it is and what the beat, the loudness and the background layer are doing now.
library;

import 'package:flutter/material.dart';

import 'ambience_icons.dart';
import 'ambience_journey.dart';
import 'ambience_journey_builder.dart';
import 'ambience_journey_goals.dart' show feelingJourneys;
import 'ambience_models.dart';
import 'ambience_tones.dart' show isAmbienceTone;

/// "Balance · 528 Hz".
String journeyHzName(double hz) {
  final id = 'solfeggio-${hz.round()}';
  final name = ambienceCatalog.where((s) => s.id == id).map((s) => s.name).firstOrNull;
  return name == null ? '${hz.round()} Hz' : '$name · ${hz.round()} Hz';
}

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
    required this.onHz,
    required this.onLive,
    required this.onSave,
    required this.onDelete,
    required this.onUnder,
    required this.onUnderReset,
    required this.controls,
    this.onIcon,
    this.enabled = true,
  });

  /// What plays the preview in the builder.
  final AmbienceControls controls;

  /// Puts another sound (null: none) under one of the journeys that come with the app, or gives it its own again.
  final Future<void> Function(String journeyId, String? soundId) onUnder;
  final Future<void> Function(String journeyId) onUnderReset;

  /// Changes the picture of a journey (only where the sounds can be changed: the playing phone).
  final Future<void> Function(String id)? onIcon;

  final AmbienceState state;
  final Future<void> Function(String id) onPlay;
  final Future<void> Function(String id) onStop;
  final Future<void> Function(JourneyTone tone) onTone;
  final Future<void> Function(double hz) onHz;
  final Future<void> Function(bool live) onLive;
  final Future<void> Function(Journey journey) onSave;
  final Future<void> Function(String id) onDelete;
  final bool enabled;

  /// The sounds that can be put underneath a journey: any that can be played, but not the tones and journeys.
  List<AmbienceSound> get _underneath => [
        for (final s in state.sounds)
          if (s.available && s.category != ambienceJourneyCategory && !isAmbienceTone(s.id)) s,
      ];

  Future<void> _build(BuildContext context, {Journey? edit}) async {
    final start = edit ?? newJourney('${journeyPrefix}own-${DateTime.now().millisecondsSinceEpoch}');
    final made = await Navigator.of(context).push<Journey>(
      MaterialPageRoute(
        builder: (_) => JourneyBuilderScreen(
          start: start,
          ambientChoices: _underneath,
          isNew: edit == null,
          musicOffered: state.music != null,
          controls: controls,
        ),
      ),
    );
    if (made != null) await onSave(made);
  }

  /// The journey as it plays: one that comes with the app has the sound the owner put under it, if they did.
  Journey _effective(Journey j) {
    final under = state.journeyUnder[j.id];
    if (under == null) return j;
    final name = under == journeyMusicId ? 'Music' : (state.sound(under)?.name ?? 'Sound');
    return j.withUnderneath(under.isEmpty ? null : under, under.isEmpty ? null : name);
  }

  /// Chooses what is under a journey that comes with the app, with a way back to its usual one.
  Future<void> _chooseUnderneath(BuildContext context, Journey original) async {
    final changed = state.journeyUnder.containsKey(original.id);
    final current = _effective(original).ambientSoundId;
    final sounds = [..._underneath]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    String label(String? id, String name) => id == original.ambientSoundId ? '$name (usual)' : name;
    final picked = await showDialog<({bool restore, String? sound})>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('Under ${original.name}'),
        children: [
          if (changed)
            ListTile(
              key: const Key('journey-under-restore'),
              leading: const Icon(Icons.restore_rounded),
              title: Text(original.ambientName == null ? 'Restore the usual: nothing' : 'Restore the usual: ${original.ambientName}'),
              onTap: () => Navigator.pop(ctx, (restore: true, sound: null)),
            ),
          ListTile(
            key: const Key('journey-under-nothing'),
            title: Text(label(null, 'Nothing')),
            trailing: current == null ? const Icon(Icons.check_rounded) : null,
            onTap: () => Navigator.pop(ctx, (restore: false, sound: null)),
          ),
          if (state.music != null || current == journeyMusicId)
            ListTile(
              key: const Key('journey-under-music'),
              title: Text(label(journeyMusicId, 'Music (the song in the player)')),
              trailing: current == journeyMusicId ? const Icon(Icons.check_rounded) : null,
              onTap: () => Navigator.pop(ctx, (restore: false, sound: journeyMusicId)),
            ),
          for (final s in sounds)
            ListTile(
              key: Key('journey-under-${s.id}'),
              title: Text(label(s.id, s.name)),
              trailing: current == s.id ? const Icon(Icons.check_rounded) : null,
              onTap: () => Navigator.pop(ctx, (restore: false, sound: s.id)),
            ),
        ],
      ),
    );
    if (picked == null) return;
    if (picked.restore) {
      await onUnderReset(original.id);
    } else {
      await onUnder(original.id, picked.sound);
    }
  }

  Future<void> _ask(BuildContext context, Journey j) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete "${j.name}"?'),
        content: const Text('The journey goes. Its made sound, if any, stays until you delete it in Settings > Journeys > Made journeys.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(key: const Key('journey-delete-yes'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) await onDelete(j.id);
  }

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
        _ToneSwitch(
          tone: state.journeyTone,
          hz: state.journeyHz,
          live: state.journeyLive,
          onTone: enabled ? onTone : null,
          onHz: enabled ? onHz : null,
          onLive: enabled ? onLive : null,
        ),
        const SizedBox(height: 8),
        const Padding(padding: EdgeInsets.fromLTRB(4, 8, 4, 0), child: Text('Sessions', key: Key('journey-sessions'))),
        for (final j in journeys)
          _JourneyCard(
            journey: _effective(j),
            state: state,
            onPlay: onPlay,
            onStop: onStop,
            enabled: enabled,
            onPicture: onIcon == null ? null : () => onIcon!(j.id),
            onUnder: () => _chooseUnderneath(context, j),
            changed: state.journeyUnder.containsKey(j.id),
          ),
        const Padding(padding: EdgeInsets.fromLTRB(4, 18, 4, 0), child: Text('By feeling', key: Key('journey-feelings'))),
        for (final j in feelingJourneys)
          _JourneyCard(
            journey: _effective(j),
            state: state,
            onPlay: onPlay,
            onStop: onStop,
            enabled: enabled,
            onPicture: onIcon == null ? null : () => onIcon!(j.id),
            onUnder: () => _chooseUnderneath(context, j),
            changed: state.journeyUnder.containsKey(j.id),
          ),
        if (state.ownJourneys.isNotEmpty)
          const Padding(padding: EdgeInsets.fromLTRB(4, 18, 4, 0), child: Text('Yours', key: Key('journey-yours'))),
        for (final j in state.ownJourneys)
          _JourneyCard(
            journey: j,
            state: state,
            onPlay: onPlay,
            onStop: onStop,
            enabled: enabled,
            onEdit: () => _build(context, edit: j),
            onDelete: () => _ask(context, j),
            onPicture: onIcon == null ? null : () => onIcon!(j.id),
          ),
        const SizedBox(height: 14),
        OutlinedButton.icon(
          key: const Key('journey-new'),
          onPressed: enabled ? () => _build(context) : null,
          icon: const Icon(Icons.add_rounded),
          label: const Text('New journey'),
        ),
      ],
    );
  }
}

class _ToneSwitch extends StatelessWidget {
  const _ToneSwitch({required this.tone, required this.hz, required this.live, required this.onTone, required this.onHz, required this.onLive});

  final JourneyTone tone;
  final double hz;
  final bool live;
  final Future<void> Function(bool live)? onLive;
  final Future<void> Function(JourneyTone tone)? onTone;
  final Future<void> Function(double hz)? onHz;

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
            if (tone == JourneyTone.solfeggio)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: DropdownButton<double>(
                  key: const Key('journey-hz'),
                  value: hz,
                  isExpanded: true,
                  dropdownColor: const Color(0xFF2A3560),
                  items: [
                    for (final f in journeyHzChoices) DropdownMenuItem(value: f, child: Text(journeyHzName(f))),
                  ],
                  onChanged: onHz == null ? null : (v) => v == null ? null : onHz!(v),
                ),
              ),
            const SizedBox(height: 6),
            Text(
              switch (tone) {
                JourneyTone.binaural => 'Binaural needs stereo headphones: each ear gets its own tone, and the beat is the difference.',
                JourneyTone.isochronic => 'Isochronic is one tone that pulses, so it also works on the speaker.',
                JourneyTone.solfeggio => 'One steady tone: only its loudness follows the journey (the beat is not used).',
              },
              key: const Key('journey-tone-note'),
              style: theme.textTheme.bodySmall?.copyWith(color: Colors.white70),
            ),
            SwitchListTile(
              key: const Key('journey-live'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Make it as it plays'),
              subtitle: Text(
                live
                    ? 'On: the sound is made while it plays, so nothing is kept and a journey starts at once. It uses a little more battery.'
                    : 'Off: the sound is made once and kept in a file, so it starts at once the next time.',
                style: theme.textTheme.bodySmall?.copyWith(color: Colors.white70),
              ),
              value: live,
              onChanged: onLive == null ? null : (v) => onLive!(v),
            ),
          ],
        ),
      ),
    );
  }
}

class _JourneyCard extends StatelessWidget {
  const _JourneyCard(
      {required this.journey, required this.state, required this.onPlay, required this.onStop, required this.enabled, this.onEdit, this.onDelete, this.onPicture, this.onUnder, this.changed = false});

  /// For a journey that comes with the app: choose the sound under it.
  final VoidCallback? onUnder;

  /// The sound under it is not the usual one.
  final bool changed;

  /// Change the picture of this journey.
  final VoidCallback? onPicture;

  /// For the owner's own journeys: change or delete it.
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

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
                        '${j.totalMinutes} min · ${state.journeyTone == JourneyTone.solfeggio ? 'steady ${state.journeyHz.round()} Hz' : j.arc}${j.ambientName == null ? '' : ' · ${j.ambientName}'}${changed ? ' (changed)' : ''}',
                        key: Key('journey-summary-${j.id}'),
                        style: theme.textTheme.bodySmall?.copyWith(color: Colors.white70),
                      ),
                    ],
                  ),
                ),
                if (onEdit != null || onPicture != null || onUnder != null)
                  PopupMenuButton<String>(
                    key: Key('journey-menu-${j.id}'),
                    onSelected: (v) => switch (v) {
                      'edit' => onEdit!(),
                      'picture' => onPicture!(),
                      'under' => onUnder!(),
                      _ => onDelete!(),
                    },
                    itemBuilder: (_) => [
                      if (onEdit != null) const PopupMenuItem(value: 'edit', child: Text('Edit')),
                      if (onUnder != null)
                        PopupMenuItem(value: 'under', child: Text(changed ? 'Change or restore the sound underneath' : 'Change the sound underneath')),
                      if (onPicture != null) const PopupMenuItem(value: 'picture', child: Text('Change the picture')),
                      if (onDelete != null) const PopupMenuItem(value: 'delete', child: Text('Delete')),
                    ],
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
            JourneyStepper(journey: j, current: here?.index, tone: state.journeyTone),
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
            if (elapsed != null && here != null) _Now(journey: j, elapsed: elapsed, index: here.index, tone: state.journeyTone, hz: state.journeyHz),
          ],
        ),
      ),
    );
  }
}

/// The five stages as dots on a line; the one it is in is lit. Tap a stage for what happens in it (or, in the
/// builder, to change it).
class JourneyStepper extends StatelessWidget {
  const JourneyStepper({super.key, required this.journey, this.current, this.onStage, this.light = true, this.tone = JourneyTone.binaural});

  final Journey journey;

  /// The tone, for what the stage details say about the beat.
  final JourneyTone tone;
  final int? current;

  /// What tapping a stage does (default: say what happens in it).
  final void Function(int index)? onStage;

  /// White on a coloured page; false for the colours of the theme.
  final bool light;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cur = current;
    final ink = light ? Colors.white : theme.colorScheme.onSurface;
    final line = light ? Colors.white38 : theme.colorScheme.outlineVariant;
    final quiet = light ? Colors.white70 : theme.colorScheme.onSurfaceVariant;
    return Row(
      children: [
        for (final (i, s) in journey.stages.indexed)
          Expanded(
            child: InkWell(
              key: Key('journey-phase-${journey.id}-$i'),
              borderRadius: BorderRadius.circular(8),
              onTap: () => onStage != null ? onStage!(i) : showJourneyStage(context, journey, i, tone: tone),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(child: Container(height: 2, color: i == 0 ? Colors.transparent : line)),
                        Container(
                          width: i == cur ? 16 : 10,
                          height: i == cur ? 16 : 10,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: cur != null && i <= cur ? ink : Colors.transparent,
                            border: Border.all(color: ink, width: 2),
                          ),
                        ),
                        Expanded(child: Container(height: 2, color: i == journey.stages.length - 1 ? Colors.transparent : line)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      s.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: i == cur ? ink : quiet,
                        fontWeight: i == cur ? FontWeight.bold : FontWeight.normal,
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
  const _Now({required this.journey, required this.elapsed, required this.index, required this.tone, required this.hz});

  final JourneyTone tone;
  final double hz;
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
          if (tone == JourneyTone.solfeggio)
            Text('Tone: ${hz.round()} Hz (steady)', key: const Key('journey-beat'))
          else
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
Future<void> showJourneyStage(BuildContext context, Journey journey, int index, {JourneyTone tone = JourneyTone.binaural}) {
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
          if (tone == JourneyTone.solfeggio) const Text('One steady tone: the beat is not used.') else Text(_ramp('Beat', s.beat, hertz)),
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

/// The made journeys one by one: what each is, how much room it takes and when it was last played, with a
/// tick to choose what to delete. A deleted one is simply made again the next time it is played.
class MadeJourneysScreen extends StatefulWidget {
  const MadeJourneysScreen({super.key, required this.storage, this.own = const []});

  final JourneyStorage storage;

  /// The owner's own journeys, to name their files.
  final List<Journey> own;

  @override
  State<MadeJourneysScreen> createState() => _MadeJourneysScreenState();
}

class _MadeJourneysScreenState extends State<MadeJourneysScreen> {
  List<MadeJourney>? _list;
  final _chosen = <String>{};
  bool _busy = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    try {
      final list = [
        for (final m in await widget.storage.list())
          if (madeJourneyOf(m.file, widget.own) case final known?)
            MadeJourney(file: m.file, name: known.journey.name, tone: known.tone, hz: known.hz, bytes: m.bytes, used: m.used)
          else if (m.file.startsWith('own-'))
            MadeJourney(file: m.file, name: 'A journey of yours that is gone', tone: null, bytes: m.bytes, used: m.used)
          else
            m,
      ];
      if (!mounted) return;
      setState(() {
        _list = list;
        _chosen.removeWhere((f) => !list.any((m) => m.file == f));
      });
    } catch (e) {
      if (mounted) setState(() => _problem = 'The made journeys could not be read.');
    }
  }

  static String _size(int bytes) => bytes < 1024 * 1024 ? '${(bytes / 1024).round()} KB' : '${(bytes / (1024 * 1024)).round()} MB';

  static String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 2) return 'just now';
    if (d.inHours < 1) return '${d.inMinutes} minutes ago';
    if (d.inDays < 1) return '${d.inHours} hours ago';
    if (d.inDays < 2) return 'yesterday';
    return '${d.inDays} days ago';
  }

  Future<void> _delete() async {
    final files = _chosen.toList();
    if (files.isEmpty) return;
    final room = _list!.where((m) => _chosen.contains(m.file)).fold(0, (sum, m) => sum + m.bytes);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${files.length} made journey${files.length == 1 ? '' : 's'}?'),
        content: Text('This frees ${_size(room)}. Each is made again, in a few seconds, the next time it is played.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(key: const Key('made-delete-yes'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.storage.delete(files);
      _chosen.clear();
      await _read();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final list = _list;
    final total = list?.fold<int>(0, (sum, m) => sum + m.bytes) ?? 0;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Made journeys'),
        actions: [
          if (list != null && list.isNotEmpty)
            TextButton(
              key: const Key('made-select-all'),
              onPressed: _busy
                  ? null
                  : () => setState(() {
                        if (_chosen.length == list.length) {
                          _chosen.clear();
                        } else {
                          _chosen.addAll(list.map((m) => m.file));
                        }
                      }),
              child: Text(_chosen.length == list.length ? 'None' : 'All'),
            ),
        ],
      ),
      body: SafeArea(
        child: _problem != null
            ? Center(child: Text(_problem!))
            : list == null
                ? const Center(child: CircularProgressIndicator())
                : list.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text('None yet. A journey is made the first time it is played, and kept.',
                              key: const Key('made-empty'), textAlign: TextAlign.center, style: theme.textTheme.bodyMedium),
                        ),
                      )
                    : Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Text('${list.length} made, ${_size(total)} together. Tick the ones to delete.',
                                  key: const Key('made-total'), style: theme.textTheme.bodySmall),
                            ),
                          ),
                          Expanded(
                            child: ListView(
                              children: [
                                for (final m in list)
                                  CheckboxListTile(
                                    key: Key('made-row-${m.file}'),
                                    value: _chosen.contains(m.file),
                                    onChanged: _busy ? null : (v) => setState(() => v == true ? _chosen.add(m.file) : _chosen.remove(m.file)),
                                    title: Text(m.tone == null ? m.name : '${m.name} · ${m.tone!.short}${m.hz == null ? '' : ' ${m.hz!.round()} Hz'}'),
                                    subtitle: Text('${_size(m.bytes)} · played ${_ago(m.used)}'),
                                  ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: SizedBox(
                              width: double.infinity,
                              child: FilledButton.icon(
                                key: const Key('made-delete'),
                                onPressed: _chosen.isEmpty || _busy ? null : _delete,
                                icon: const Icon(Icons.delete_outline_rounded),
                                label: Text(_chosen.isEmpty ? 'Delete' : 'Delete ${_chosen.length}'),
                              ),
                            ),
                          ),
                        ],
                      ),
      ),
    );
  }
}
