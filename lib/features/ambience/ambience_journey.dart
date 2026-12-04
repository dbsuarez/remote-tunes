/// Journeys: a session that builds, peaks and eases off over 15 to 45 minutes. The beat (or pulse) rate, the
/// loudness and a background layer (rain, ocean, wind) follow a curve of five stages. Plain code, shared by the
/// playing phone and the one controlling it; the sound itself is made by `ambience_journey_render.dart`.
library;

import 'dart:convert';

import 'ambience_journey_goals.dart' show feelingJourneys;

/// The group the journeys are in.
const ambienceJourneyCategory = 'Journeys';

/// What a journey's "sound underneath" is when it is the song in the player: it fades in and out like the others and stops with the journey.
const journeyMusicId = '@music';

/// The journey being tried in the builder: it is not kept, and plays a squeezed version of what is being made.
const journeyPreviewId = '${journeyPrefix}own-preview';

/// How long the preview of a journey is.
const journeyPreviewMinutes = 1.5;

/// Journey sound ids start with this.
const journeyPrefix = 'journey-';

bool isJourneyId(String soundId) => soundId.startsWith(journeyPrefix);

/// What the tone of a journey is: two tones apart for each ear (headphones), one tone that pulses (works on the
/// speaker too), or one steady tone whose loudness is all that changes (a Solfeggio tone).
enum JourneyTone { binaural, isochronic, solfeggio }

extension JourneyToneX on JourneyTone {
  String get label => switch (this) {
        JourneyTone.binaural => 'Binaural (headphones)',
        JourneyTone.isochronic => 'Isochronic (speaker or headphones)',
        JourneyTone.solfeggio => 'Solfeggio (one steady tone)',
      };

  String get short => switch (this) {
        JourneyTone.binaural => 'Binaural',
        JourneyTone.isochronic => 'Isochronic',
        JourneyTone.solfeggio => 'Solfeggio',
      };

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

  Map<String, dynamic> toJson() => {
        'name': name,
        'min': minutes,
        'beat': [beat.$1, beat.$2],
        'vol': [volume.$1, volume.$2],
        'amb': [ambient.$1, ambient.$2],
        'why': purpose,
      };

  /// Reads a stage; anything out of range is brought into it.
  static JourneyStage? fromJson(Object? j) {
    if (j is! Map) return null;
    (double, double)? pair(String key, double lo, double hi) {
      final v = j[key];
      if (v is! List || v.length != 2 || v[0] is! num || v[1] is! num) return null;
      double c(num n) => n.toDouble().isFinite ? n.toDouble().clamp(lo, hi) : lo;
      return (c(v[0] as num), c(v[1] as num));
    }

    final beat = pair('beat', journeyLowestBeat, journeyHighestBeat);
    final vol = pair('vol', 0, journeyLoudest);
    final amb = pair('amb', 0, 1);
    final minutes = j['min'];
    if (beat == null || vol == null || amb == null || minutes is! num || !minutes.isFinite) return null;
    return JourneyStage(
      name: j['name'] is String && (j['name'] as String).isNotEmpty ? _cut(j['name'] as String, 30) : 'Stage',
      minutes: minutes.toDouble().clamp(0.1, journeyLongestMinutes),
      beat: beat,
      volume: vol,
      ambient: amb,
      purpose: j['why'] is String ? _cut(j['why'] as String, 200) : '',
    );
  }
}

/// What a journey of the owner's own may be: the beats it can reach, the loudest tone, the longest session
/// and the longest name.
const journeyLowestBeat = 0.5;
const journeyHighestBeat = 20.0;
const journeyLoudest = 0.5;
const journeyLongestMinutes = 60.0;
const journeyNameLength = 30;

String _cut(String s, int length) => s.length <= length ? s : s.substring(0, length);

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

  /// The same journey with another sound underneath (null: nothing). One that had no sound underneath gets the usual
  /// shape for it: it comes in during the Build stage and goes out in the last.
  Journey withUnderneath(String? soundId, String? soundName) {
    const usual = [(0.0, 0.0), (0.0, 1.0), (1.0, 1.0), (1.0, 1.0), (1.0, 0.0)];
    final shaped = stages.any((s) => s.ambient.$1 > 0 || s.ambient.$2 > 0) || stages.length != usual.length
        ? stages
        : [
            for (final (i, s) in stages.indexed)
              JourneyStage(name: s.name, minutes: s.minutes, beat: s.beat, volume: s.volume, ambient: usual[i], purpose: s.purpose),
          ];
    return Journey(
      id: id,
      name: name,
      blurb: blurb,
      stages: soundId == null ? stages : shaped,
      ambientSoundId: soundId,
      ambientName: soundId == null ? null : soundName,
    );
  }

  /// One of the owner's own (not one that comes with the app).
  bool get own => id.startsWith('${journeyPrefix}own-');

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (blurb.isNotEmpty) 'blurb': blurb,
        if (ambientSoundId != null) 'amb': ambientSoundId,
        if (ambientName != null) 'ambName': ambientName,
        'stages': [for (final s in stages) s.toJson()],
      };

  /// Reads one of the owner's journeys; null if it is not a journey that can be made (five stages, at most an hour).
  static Journey? fromJson(Object? j) {
    if (j is! Map || j['id'] is! String || j['name'] is! String) return null;
    final id = j['id'] as String;
    if (!id.startsWith('${journeyPrefix}own-') || id.length > 60) return null;
    final raw = j['stages'];
    if (raw is! List || raw.length != 5) return null;
    final stages = [for (final s in raw) JourneyStage.fromJson(s)];
    if (stages.contains(null)) return null;
    final journey = Journey(
      id: id,
      name: (j['name'] as String).trim().isEmpty ? 'My journey' : _cut((j['name'] as String).trim(), journeyNameLength),
      blurb: j['blurb'] is String ? _cut(j['blurb'] as String, 120) : '',
      stages: [for (final s in stages) s!],
      ambientSoundId: j['amb'] is String && (j['amb'] as String).length <= 60 ? j['amb'] as String : null,
      ambientName: j['ambName'] is String && (j['ambName'] as String).length <= 40 ? j['ambName'] as String : null,
    );
    return journey.totalSeconds > journeyLongestMinutes * 60 ? null : journey;
  }

  /// The definition as text that goes where a sound's file name would (the files make it from this).
  String get encoded => base64Url.encode(utf8.encode(jsonEncode(toJson())));

  static Journey? decode(String text) {
    try {
      return fromJson(jsonDecode(utf8.decode(base64Url.decode(text))));
    } catch (_) {
      return null;
    }
  }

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
  String keyFor(JourneyTone tone, {double hz = journeyDefaultHz}) {
    final b = StringBuffer('v$journeyRenderVersion|${tone.name}|${tone == JourneyTone.solfeggio ? hz : journeyCarrier}');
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

/// The steady tone of a Solfeggio journey: the frequencies to choose from, and the one used unless another is chosen.
const journeyHzChoices = <double>[174, 285, 396, 417, 528, 639, 741, 852, 963];
const journeyDefaultHz = 528.0;

/// [hz] if it is one of the choices, else the usual one.
double journeyHzOr(Object? hz) => hz is num && journeyHzChoices.contains(hz.toDouble()) ? hz.toDouble() : journeyDefaultHz;

/// What is asked of the files for a journey's sound: the tone, the frequency for Solfeggio, and for one of the
/// owner's own the definition to make it from (`journey:binaural:528:<definition>`).
String journeyRequest(JourneyTone tone, double hz, [Journey? own]) =>
    'journey:${tone.name}:${hz.round()}${own == null ? '' : ':${own.encoded}'}';

({JourneyTone tone, double hz, String? definition})? parseJourneyRequest(String? text) {
  final p = text?.split(':');
  if (p == null || p.length < 3 || p.length > 4 || p[0] != 'journey') return null;
  return (tone: JourneyToneX.parse(p[1]), hz: journeyHzOr(double.tryParse(p[2])), definition: p.length == 4 ? p[3] : null);
}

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
  const MadeJourney({required this.file, required this.name, required this.tone, required this.bytes, required this.used, this.hz});

  /// The tone of a Solfeggio journey.
  final double? hz;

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
({Journey journey, JourneyTone tone, double? hz})? madeJourneyOf(String fileName, [Iterable<Journey> own = const []]) {
  final stem = fileName.endsWith('.wav') ? fileName.substring(0, fileName.length - 4) : fileName;
  for (final j in [...journeys, ...feelingJourneys, ...own]) {
    for (final t in JourneyTone.values) {
      if (t == JourneyTone.solfeggio) {
        for (final hz in journeyHzChoices) {
          if (j.keyFor(t, hz: hz) == stem) return (journey: j, tone: t, hz: hz);
        }
      } else if (j.keyFor(t) == stem) {
        return (journey: j, tone: t, hz: null);
      }
    }
  }
  return null;
}

/// The journey with this sound id (one of the four, or one of the feelings), or null.
Journey? journeyById(String soundId) {
  for (final j in journeys) {
    if (j.id == soundId) return j;
  }
  for (final j in feelingJourneys) {
    if (j.id == soundId) return j;
  }
  return null;
}

/// "7 Hz", "7.5 Hz".
String hertz(double v) => '${v.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '')} Hz';
