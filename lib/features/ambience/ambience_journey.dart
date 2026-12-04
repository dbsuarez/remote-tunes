/// Journeys: a session that builds, peaks and eases off over 15 to 45 minutes. The beat (or pulse) rate, the
/// loudness and a background layer (rain, ocean, wind) follow a curve of five stages. Plain code, shared by the
/// playing phone and the one controlling it; the sound itself is made by `ambience_journey_render.dart`.
library;

/// The group the journeys are in.
const ambienceJourneyCategory = 'Journeys';

/// Journey sound ids start with this.
const journeyPrefix = 'journey-';

bool isJourneyId(String soundId) => soundId.startsWith(journeyPrefix);

/// What the tone of a journey is: two tones apart for each ear (headphones), or one tone that pulses
/// (works on the speaker too).
enum JourneyTone { binaural, isochronic }

extension JourneyToneX on JourneyTone {
  String get label => this == JourneyTone.binaural ? 'Binaural (headphones)' : 'Isochronic (speaker or headphones)';

  String get short => this == JourneyTone.binaural ? 'Binaural' : 'Isochronic';

  static JourneyTone parse(Object? name) => JourneyTone.values.where((t) => t.name == name).firstOrNull ?? JourneyTone.binaural;
}

/// One stage: how long it lasts and what changes in it. Values are the start and the end of the stage;
/// between them they move smoothly.
class JourneyStage {
  const JourneyStage({
    required this.name,
    required this.minutes,
    required this.beat,
    required this.volume,
    required this.ambient,
    required this.purpose,
  });

  final String name;
  final double minutes;

  /// The beat or pulse in Hz: at the start of the stage and at its end.
  final (double, double) beat;

  /// The tone's loudness, 0 to 1 (the tone is made at half of it).
  final (double, double) volume;

  /// The background layer, 0 (silent) to 1 (as loud as it is set).
  final (double, double) ambient;

  /// One line for the person: why this stage is there.
  final String purpose;

  double get seconds => minutes * 60;
}

/// A whole session.
class Journey {
  const Journey({required this.id, required this.name, required this.blurb, required this.stages, this.ambientSoundId, this.ambientName});

  /// A sound id, starting with [journeyPrefix].
  final String id;
  final String name;
  final String blurb;
  final List<JourneyStage> stages;

  /// The ambience sound that fades in and out under the tone (null: none).
  final String? ambientSoundId;
  final String? ambientName;

  double get totalSeconds => stages.fold(0.0, (sum, s) => sum + s.seconds);
  int get totalMinutes => (totalSeconds / 60).round();

  /// The lowest, the highest and the last beat, for a summary such as "4 → 10 → 4 Hz".
  String get arc {
    String n(double v) => v.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
    final points = <double>[stages.first.beat.$1];
    for (final s in stages) {
      points.add(s.beat.$2);
    }
    // Keep only the turning points: where it starts, its highest or lowest, and where it ends.
    final keep = <double>[points.first];
    for (var i = 1; i < points.length - 1; i++) {
      final up = points[i] > points[i - 1] && points[i] >= points[i + 1];
      final down = points[i] < points[i - 1] && points[i] <= points[i + 1];
      if ((up || down) && points[i] != keep.last) keep.add(points[i]);
    }
    if (points.last != keep.last) keep.add(points.last);
    return '${keep.map(n).join(' → ')} Hz';
  }

  /// Where [seconds] into the session is: the stage, and how far through it (0 to 1). Past the end it is the
  /// end of the last stage.
  ({int index, double through}) at(double seconds) {
    var rest = seconds < 0 ? 0.0 : seconds;
    for (var i = 0; i < stages.length; i++) {
      final length = stages[i].seconds;
      if (rest < length) return (index: i, through: length == 0 ? 1 : rest / length);
      rest -= length;
    }
    return (index: stages.length - 1, through: 1);
  }

  double _value(double seconds, (double, double) Function(JourneyStage s) pick) {
    final p = at(seconds);
    final (from, to) = pick(stages[p.index]);
    return from + (to - from) * _smooth(p.through);
  }

  /// The beat or pulse (Hz) [seconds] into the session.
  double beatAt(double seconds) => _value(seconds, (s) => s.beat);

  /// The tone's loudness, 0 to 1.
  double volumeAt(double seconds) => _value(seconds, (s) => s.volume);

  /// The background layer, 0 to 1.
  double ambientAt(double seconds) => _value(seconds, (s) => s.ambient);

  /// A key for the sound that is made from this journey and [tone]: it changes when anything that is heard
  /// does, so a kept file is used again only when it is still right.
  String keyFor(JourneyTone tone) {
    final b = StringBuffer('v$journeyRenderVersion|${tone.name}|$journeyCarrier');
    for (final s in stages) {
      b.write('|${s.minutes},${s.beat.$1},${s.beat.$2},${s.volume.$1},${s.volume.$2}');
    }
    var h = 0x811c9dc5; // FNV-1a
    for (final c in b.toString().codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0xffffffff;
    }
    return '${id.substring(journeyPrefix.length)}-${h.toRadixString(16).padLeft(8, '0')}';
  }
}

/// Changes whenever the way a journey is made changes, so old files are not used.
const journeyRenderVersion = 1;

/// The tone both ears are built around (binaural), or the tone that pulses (isochronic), in Hz.
const journeyCarrier = 200.0;

/// Smooth in and out (no corners where a stage starts or ends).
double _smooth(double t) {
  final x = t.clamp(0.0, 1.0);
  return x * x * (3 - 2 * x);
}

const _settle = 'Ease in at a low level and find a steady base.';
const _build = 'Climb gradually: more intensity, a little at a time.';
const _peak = 'Stay at the highest point.';
const _release = 'Come back down slowly.';
const _fade = 'Return to the base and end quietly.';

/// The four journeys that come with the app.
const journeys = <Journey>[
  Journey(
    id: '${journeyPrefix}build',
    name: 'Build',
    blurb: 'A steady climb to a long peak and back.',
    ambientSoundId: 'rain',
    ambientName: 'Rain',
    stages: [
      JourneyStage(name: 'Settle', minutes: 2, beat: (4, 4), volume: (0, 0.2), ambient: (0, 0), purpose: _settle),
      JourneyStage(name: 'Build', minutes: 8, beat: (4, 10), volume: (0.2, 0.5), ambient: (0, 1), purpose: _build),
      JourneyStage(name: 'Peak', minutes: 10, beat: (10, 10), volume: (0.5, 0.5), ambient: (1, 1), purpose: _peak),
      JourneyStage(name: 'Release', minutes: 5, beat: (10, 4), volume: (0.5, 0.2), ambient: (1, 1), purpose: _release),
      JourneyStage(name: 'Fade Out', minutes: 5, beat: (4, 4), volume: (0.2, 0), ambient: (1, 0), purpose: _fade),
    ],
  ),
  Journey(
    id: '${journeyPrefix}deep-dive',
    name: 'Deep Dive',
    blurb: 'Slower and longer, with the sea underneath.',
    ambientSoundId: 'ocean',
    ambientName: 'Waves',
    stages: [
      JourneyStage(name: 'Settle', minutes: 3, beat: (2, 2), volume: (0, 0.2), ambient: (0, 0), purpose: _settle),
      JourneyStage(name: 'Build', minutes: 12, beat: (2, 8), volume: (0.2, 0.5), ambient: (0, 1), purpose: _build),
      JourneyStage(name: 'Peak', minutes: 15, beat: (8, 8), volume: (0.5, 0.5), ambient: (1, 1), purpose: _peak),
      JourneyStage(name: 'Release', minutes: 7.5, beat: (8, 2), volume: (0.5, 0.2), ambient: (1, 1), purpose: _release),
      JourneyStage(name: 'Fade Out', minutes: 7.5, beat: (2, 2), volume: (0.2, 0), ambient: (1, 0), purpose: _fade),
    ],
  ),
  Journey(
    id: '${journeyPrefix}quick-spark',
    name: 'Quick Spark',
    blurb: 'A short, livelier session.',
    stages: [
      JourneyStage(name: 'Settle', minutes: 1, beat: (6, 6), volume: (0, 0.2), ambient: (0, 0), purpose: _settle),
      JourneyStage(name: 'Build', minutes: 4, beat: (6, 12), volume: (0.2, 0.5), ambient: (0, 0), purpose: _build),
      JourneyStage(name: 'Peak', minutes: 5, beat: (12, 12), volume: (0.5, 0.5), ambient: (0, 0), purpose: _peak),
      JourneyStage(name: 'Release', minutes: 2.5, beat: (12, 6), volume: (0.5, 0.2), ambient: (0, 0), purpose: _release),
      JourneyStage(name: 'Fade Out', minutes: 2.5, beat: (6, 6), volume: (0.2, 0), ambient: (0, 0), purpose: _fade),
    ],
  ),
  Journey(
    id: '${journeyPrefix}wind-down',
    name: 'Wind Down',
    blurb: 'From alert to very slow, with a soft wind.',
    ambientSoundId: 'wind',
    ambientName: 'Light wind',
    stages: [
      JourneyStage(name: 'Settle', minutes: 1.5, beat: (10, 10), volume: (0, 0.3), ambient: (0, 0), purpose: _settle),
      JourneyStage(name: 'Build', minutes: 5, beat: (10, 4), volume: (0.3, 0.3), ambient: (0, 1), purpose: 'Slow right down, a little at a time.'),
      JourneyStage(name: 'Peak', minutes: 6, beat: (4, 4), volume: (0.3, 0.3), ambient: (1, 1), purpose: 'Stay at the slow base.'),
      JourneyStage(name: 'Release', minutes: 4, beat: (4, 2), volume: (0.3, 0.2), ambient: (1, 1), purpose: 'Slower still.'),
      JourneyStage(name: 'Fade Out', minutes: 3.5, beat: (2, 2), volume: (0.2, 0), ambient: (1, 0), purpose: _fade),
    ],
  ),
];

/// A made sound of a journey, as the list of made journeys shows it.
class MadeJourney {
  const MadeJourney({required this.file, required this.name, required this.tone, required this.bytes, required this.used});

  /// The file's name (what to ask to delete).
  final String file;

  /// The journey's name, or a note when it is from an older version of the app.
  final String name;

  /// Null when the file is not one this version would make.
  final JourneyTone? tone;
  final int bytes;

  /// When it was last played (or made).
  final DateTime used;
}

/// Reading and taking away the made sounds of journeys (on the playing phone).
abstract class JourneyStorage {
  Future<List<MadeJourney>> list();
  Future<void> delete(Iterable<String> files);
}

/// The journey and tone a file name is for ("build-1a2b3c4d.wav"), or null if this version would not make it.
({Journey journey, JourneyTone tone})? madeJourneyOf(String fileName) {
  final stem = fileName.endsWith('.wav') ? fileName.substring(0, fileName.length - 4) : fileName;
  for (final j in journeys) {
    for (final t in JourneyTone.values) {
      if (j.keyFor(t) == stem) return (journey: j, tone: t);
    }
  }
  return null;
}

/// The journey with this sound id, or null.
Journey? journeyById(String soundId) {
  for (final j in journeys) {
    if (j.id == soundId) return j;
  }
  return null;
}

/// "7 Hz", "7.5 Hz".
String hertz(double v) => '${v.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '')} Hz';
