/// Starting points for a journey of your own, by feeling: a gentle shape for the beat and the loudness that you
/// can then change. These are ordinary curves built from the usual ranges of brainwave rhythms (slow and deep
/// up to fast and alert). They are sound shapes only: they promise no effect. Plain code.
library;

import 'ambience_journey.dart';

/// One starting point: where the beat begins, the level it climbs (or sinks) to and holds, and where it ends.
class JourneyGoal {
  const JourneyGoal({
    required this.id,
    required this.name,
    required this.blurb,
    required this.from,
    required this.target,
    required this.end,
    this.volume = 0.5,
    this.minutes = 20,
    this.underneath,
    this.underneathName,
  });

  /// How long its ready-made journey is.
  final double minutes;

  final String id;
  final String name;

  /// One plain line: what it sounds like.
  final String blurb;

  /// The beat (Hz) at the start, held at the peak, and at the end.
  final double from;
  final double target;
  final double end;

  /// The loudest it gets (0 to 0.5).
  final double volume;

  /// A sound that suits it underneath (an id, and its name), or none.
  final String? underneath;
  final String? underneathName;

  /// "4 → 10 → 4 Hz" style summary of the beat.
  String get arc {
    String n(double v) => v.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
    return '${n(from)} → ${n(target)}${end == target ? '' : ' → ${n(end)}'} Hz';
  }
}

/// The feelings to start from, from the quietest to the liveliest.
const journeyGoals = <JourneyGoal>[
  JourneyGoal(id: 'sleep', name: 'Sleep', blurb: 'Slow and quiet, down to the slowest beats.', from: 6, target: 1.5, end: 1.5, volume: 0.3, minutes: 45, underneath: 'rain', underneathName: 'Rain'),
  JourneyGoal(id: 'deep-rest', name: 'Deep rest', blurb: 'Very slow and soft, for lying still.', from: 5, target: 2, end: 2, volume: 0.3, minutes: 45, underneath: 'ocean', underneathName: 'Waves'),
  JourneyGoal(id: 'calm', name: 'Calm', blurb: 'Settles you down to a gentle, steady rhythm.', from: 10, target: 7, end: 6, volume: 0.4, minutes: 20, underneath: 'rain', underneathName: 'Rain'),
  JourneyGoal(id: 'relax', name: 'Relax', blurb: 'Unwinds you into a loose, easy state.', from: 12, target: 8, end: 6, volume: 0.4, minutes: 20, underneath: 'wind', underneathName: 'Light wind'),
  JourneyGoal(id: 'meditate', name: 'Meditate', blurb: 'A slow, dreamy base for sitting quietly.', from: 8, target: 5, end: 4, volume: 0.35, minutes: 20, underneath: 'ocean', underneathName: 'Waves'),
  JourneyGoal(id: 'warm', name: 'Warm', blurb: 'A slow, warm, relaxed mood that builds gently.', from: 7, target: 9, end: 6, volume: 0.4, minutes: 20, underneath: 'rain', underneathName: 'Rain'),
  JourneyGoal(id: 'creative', name: 'Creative', blurb: 'A loose, wandering rhythm between dreamy and awake.', from: 8, target: 7, end: 6, volume: 0.4, minutes: 25, underneath: 'wind', underneathName: 'Light wind'),
  JourneyGoal(id: 'uplift', name: 'Uplift', blurb: 'A light, cheerful lift that rises and stays up.', from: 8, target: 12, end: 9, volume: 0.45, minutes: 15),
  JourneyGoal(id: 'focus', name: 'Focus', blurb: 'Climbs to a steady, awake rhythm for work.', from: 8, target: 14, end: 10, volume: 0.45, minutes: 25),
  JourneyGoal(id: 'bright', name: 'Bright', blurb: 'Lively and clear, with an upbeat pulse.', from: 9, target: 16, end: 10, volume: 0.45, minutes: 15),
  JourneyGoal(id: 'energise', name: 'Energise', blurb: 'The liveliest: climbs high and stays there.', from: 10, target: 18, end: 11, volume: 0.5, minutes: 15),
];

/// What a beat is usually described as, in plain words (not a claim of any effect).
String beatWord(double hz) {
  if (hz < 2) return 'very slow, deepest rest';
  if (hz < 4) return 'slow, deep rest';
  if (hz < 8) return 'dreamy, meditative';
  if (hz < 12) return 'calm and relaxed';
  if (hz < 15) return 'awake, relaxed focus';
  return 'lively, alert';
}

/// How the minutes of a journey are shared between its five stages.
const _shares = [2.0, 8.0, 10.0, 5.0, 5.0];

/// A journey of [minutes] shaped as [goal]: it settles at the first beat, moves to the target, holds it, comes back to
/// the end beat and fades. [underneathId] is the sound that fades in under it (null: none).
Journey journeyForGoal(String id, JourneyGoal goal, {required double minutes, String? underneathId, String? underneathName, String? name}) {
  final v = goal.volume;
  JourneyStage stage(String stageName, int i, (double, double) beat, (double, double) volume, (double, double) layer, String why) =>
      JourneyStage(name: stageName, minutes: minutes * _shares[i] / 30, beat: beat, volume: volume, ambient: underneathId == null ? (0, 0) : layer, purpose: why);
  return Journey(
    id: id,
    name: name ?? goal.name,
    blurb: goal.blurb,
    ambientSoundId: underneathId,
    ambientName: underneathName,
    stages: [
      stage('Settle', 0, (goal.from, goal.from), (0, v * 0.4), (0, 0), 'Ease in at a low level and find a steady base.'),
      stage('Build', 1, (goal.from, goal.target), (v * 0.4, v), (0, 1), 'Move gradually towards the beat of this feeling.'),
      stage('Peak', 2, (goal.target, goal.target), (v, v), (1, 1), 'Stay with it.'),
      stage('Release', 3, (goal.target, goal.end), (v, v * 0.4), (1, 1), 'Come back down slowly.'),
      stage('Fade Out', 4, (goal.end, goal.end), (v * 0.4, 0), (1, 0), 'Return to the base and end quietly.'),
    ],
  );
}

/// The ready-made journeys of the feelings, each its length (ids `journey-feel-sleep`, ...).
final feelingJourneys = <Journey>[
  for (final g in journeyGoals)
    journeyForGoal('${journeyPrefix}feel-${g.id}', g, minutes: g.minutes, underneathId: g.underneath, underneathName: g.underneathName),
];
