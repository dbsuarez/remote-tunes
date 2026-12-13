/// SBG sessions: the text files of SBaGen, a program that plays binaural beats. A file names some tone sets
/// (`alpha: pink/40 300+10/10`: pink noise at 40% and a 300 Hz tone with a 10 Hz beat at 10%) and then says when each is
/// heard (`+00:15:00 alpha ->`: from 15 minutes in, sliding on to the next one). This reads them into a plain timeline.
/// Plain code, shared by the playing phone and the one controlling it.
library;

import '../../core/plain_error.dart';

/// The group the imported sessions are in.
const ambienceSbgCategory = 'SBG sessions';

/// Imported session ids start with this.
const sbgPrefix = 'sbg-';

bool isSbgId(String soundId) => soundId.startsWith(sbgPrefix);

/// How long the preview of a session is (the whole of it squeezed into this).
const sbgTrialSeconds = 90.0;

/// The longest a session may be, and the most that is read from a file.
const sbgLongestMinutes = 720.0;
const sbgMostBytes = 300 * 1024;
const sbgMostLines = 5000;

/// A file that cannot be read, with the reason in plain words.
class SbgFormatException implements Exception, PlainError {
  const SbgFormatException(this.message);
  @override
  final String message;
  @override
  String toString() => message;
}

/// How a tone is made: `+` binaural (a tone for each ear, a beat apart), `-` the same with the ears swapped, `@`
/// isochronic (one tone that pulses), `spin:` one tone that moves from ear to ear.
enum SbgKind { binaural, reversed, isochronic, spin }

class SbgVoice {
  const SbgVoice(this.kind, this.carrier, this.beat, this.amp);

  final SbgKind kind;

  /// The tone it is built around, in Hz.
  final double carrier;

  /// The beat, the pulse or the spin, in Hz.
  final double beat;

  /// How loud, 0 to 1.
  final double amp;
}

/// What is heard at one time: some tones and a level of pink noise (0 to 1). No voices and no noise is silence.
class SbgTone {
  const SbgTone({this.voices = const [], this.pink = 0});

  final List<SbgVoice> voices;
  final double pink;

  bool get silent => pink == 0 && voices.every((v) => v.amp == 0);
}

/// "At this time, this tone set, and (with `->`) slide on to the next".
class SbgPoint {
  const SbgPoint(this.seconds, this.tone, this.ramp);

  final double seconds;

  /// The name of the tone set (in capitals).
  final String tone;
  final bool ramp;
}

class SbgSession {
  const SbgSession({required this.name, required this.notes, required this.tones, required this.points, this.ignored = const []});

  final String name;

  /// What the file says about itself in its `##` lines.
  final List<String> notes;
  final Map<String, SbgTone> tones;

  /// In time order, the first at 0.
  final List<SbgPoint> points;

  /// Parts of the file this app cannot play, such as bells or other kinds of noise.
  final List<String> ignored;

  double get totalSeconds => points.last.seconds;
  int get totalMinutes => (totalSeconds / 60).round();

  /// How many tone sets are heard.
  int get stages => points.length - 1;

  /// The same session squeezed into [seconds], for a preview.
  SbgSession squeezed(double seconds) {
    final scale = totalSeconds <= 0 ? 1.0 : seconds / totalSeconds;
    return SbgSession(
      name: name,
      notes: notes,
      tones: tones,
      points: [for (final p in points) SbgPoint(p.seconds * scale, p.tone, p.ramp)],
      ignored: ignored,
    );
  }

  static const _t = r'\d+:\d+(?::\d+)?';
  static final _time = RegExp(r'^(NOW(\+' + _t + r')*|\+?' + _t + r'(\+' + _t + r')*)$', caseSensitive: false);

  /// What a file that names one tone set and no end plays for.
  static const openEndedSeconds = 1800.0;
  static final _def = RegExp(r'^([A-Za-z0-9_\-]+)\s*:\s*(.*)$');
  static final _voice = RegExp(r'^(spin:)?(\d*\.?\d+)([+@-])(\d*\.?\d+)/(\d*\.?\d+)$', caseSensitive: false);
  static final _noise = RegExp(r'^(pink|white|brown)/(\d*\.?\d+)$', caseSensitive: false);

  /// Reads a session from the text of a file. Throws [SbgFormatException] with what is wrong.
  static SbgSession parse(String text, {String fallbackName = 'Session'}) {
    if (text.length > sbgMostBytes) throw const SbgFormatException('That file is too big to be a session.');
    final lines = text.split(RegExp(r'\r\n|\r|\n'));
    if (lines.length > sbgMostLines) throw const SbgFormatException('That file has too many lines to be a session.');
    var name = '';
    final notes = <String>[];
    final tones = <String, SbgTone>{};
    final ignored = <String>{};
    final timed = <({double seconds, String tone, bool ramp})>[];
    double clock(String t) {
      // "NOW", "+00:15", "NOW+20:33:00+00:00:01": the pieces add up.
      var sum = 0.0;
      final u = t.toUpperCase().replaceFirst('NOW', '');
      final pieces = u.split('+');
      for (var i = 0; i < pieces.length; i++) {
        if (pieces[i].isEmpty) continue;
        final n = pieces[i].split(':').map(int.parse).toList();
        // "07:30" on its own is a time of day (hours and minutes); "+07:30" counts minutes and seconds.
        final bare = i == 0 && !u.startsWith('+');
        sum += n.length == 3 ? n[0] * 3600.0 + n[1] * 60 + n[2] : (bare ? n[0] * 3600.0 + n[1] * 60 : n[0] * 60.0 + n[1]);
      }
      return sum;
    }

    for (final raw in lines) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#')) {
        final note = line.replaceFirst(RegExp(r'^#+\s?'), '').trim();
        if (note.isNotEmpty) {
          if (name.isEmpty) name = note;
          notes.add(note);
        }
        continue;
      }
      if (line.startsWith('-')) continue; // options of the program, such as -SE
      // A timed line: "NOW name", "+00:15:00 name", "+00:15:00 name ->".
      final parts = line.split(RegExp(r'\s+'));
      if (_time.hasMatch(parts.first) && parts.length >= 2) {
        // "name", "name ->", and the forms "== name ->" and "-> name" some files use.
        var rest = parts.skip(1).where((x) => x != '==').join(' ');
        final lead = rest.startsWith('->');
        if (lead) rest = rest.substring(2).trim();
        final ramp = lead || rest.endsWith('->');
        final tone = (rest.endsWith('->') ? rest.substring(0, rest.length - 2) : rest).trim().toUpperCase();
        if (tone.isEmpty || tone.contains(' ')) throw SbgFormatException('Cannot read the line "$line".');
        // A first line of "NOW+20:33:00+..." only says when it starts; the others count from there.
        final start = timed.isEmpty && parts.first.toUpperCase().startsWith('NOW');
        timed.add((seconds: start ? 0 : clock(parts.first), tone: tone, ramp: ramp));
        continue;
      }
      final def = _def.firstMatch(line);
      if (def != null) {
        final voices = <SbgVoice>[];
        var pink = 0.0;
        var off = false;
        for (final token in def.group(2)!.split(RegExp(r'\s+')).where((t) => t.isNotEmpty)) {
          final v = _voice.firstMatch(token);
          final n = _noise.firstMatch(token);
          if (token == '-') {
            off = true;
          } else if (v != null) {
            final kind = v.group(1) != null
                ? SbgKind.spin
                : switch (v.group(3)) {
                    '@' => SbgKind.isochronic,
                    '-' => SbgKind.reversed,
                    _ => SbgKind.binaural,
                  };
            final carrier = double.parse(v.group(2)!), beat = double.parse(v.group(4)!), amp = double.parse(v.group(5)!);
            voices.add(SbgVoice(kind, carrier.clamp(0.0, 4000.0), beat.clamp(0.0, 1000.0), (amp / 100).clamp(0.0, 1.0)));
          } else if (n != null && n.group(1)!.toLowerCase() == 'pink') {
            pink = (double.parse(n.group(2)!) / 100).clamp(0.0, 1.0);
          } else {
            ignored.add(token.length > 30 ? token.substring(0, 30) : token);
          }
        }
        if (tones.length >= 500) throw const SbgFormatException('That file has too many tone sets to be a session.');
        tones[def.group(1)!.toUpperCase()] = off ? const SbgTone() : SbgTone(voices: voices, pink: pink);
        continue;
      }
      throw SbgFormatException('Cannot read the line "${line.length > 60 ? '${line.substring(0, 60)}…' : line}".');
    }

    if (timed.isEmpty) throw const SbgFormatException('That file does not say when its tones are heard (it has no timed lines).');
    // One timed line plays that tone set steadily (SBaGen would go on for ever: here, half an hour).
    if (timed.length == 1) timed.add((seconds: timed.first.seconds + openEndedSeconds, tone: timed.first.tone, ramp: false));
    if (timed.length > 2000) throw const SbgFormatException('That file has too many timed lines to be a session.');
    final base = timed.first.seconds;
    final points = <SbgPoint>[];
    for (final t in timed) {
      if (!tones.containsKey(t.tone)) throw SbgFormatException('The tone set "${t.tone}" is used but not defined.');
      // A time earlier than the one before is after midnight, as in SBaGen.
      var at = t.seconds - base;
      if (points.isNotEmpty) {
        while (at < points.last.seconds) {
          at += 86400;
        }
      } else if (at < 0) {
        at = 0;
      }
      points.add(SbgPoint(at, t.tone, t.ramp));
    }
    if (points.last.seconds <= 0) throw const SbgFormatException('That session has no length.');
    if (points.last.seconds > sbgLongestMinutes * 60) {
      throw SbgFormatException('That session is longer than ${sbgLongestMinutes.round()} minutes.');
    }
    final titled = name.isNotEmpty && name.length <= 48 && !RegExp(r'^(please note|from |this |posted |note[: ])', caseSensitive: false).hasMatch(name);
    return SbgSession(name: titled ? name : fallbackName, notes: notes, tones: tones, points: points, ignored: ignored.toList());
  }
}

/// One imported session as the list shows it: what it is called, where it was filed (a group, and how strong the
/// folder it came from said it was), and how long it is.
class SbgInfo {
  const SbgInfo({required this.id, required this.name, required this.group, required this.strength, required this.minutes, required this.stages});

  final String id;
  final String name;
  final String group;
  final String strength;
  final int minutes;
  final int stages;

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'g': group, if (strength.isNotEmpty) 's': strength, 'min': minutes, 'n': stages};

  static SbgInfo? fromJson(Object? j) {
    if (j is! Map || j['id'] is! String || !isSbgId(j['id'] as String) || (j['id'] as String).length > 60) return null;
    String text(Object? v, int most) => v is String ? (v.length <= most ? v : v.substring(0, most)) : '';
    int whole(Object? v) => v is num && v.isFinite ? v.toInt().clamp(0, 100000) : 0;
    final name = text(j['name'], 80);
    if (name.isEmpty) return null;
    return SbgInfo(
      id: j['id'] as String,
      name: name,
      group: text(j['g'], 60).isEmpty ? 'Imported' : text(j['g'], 60),
      strength: text(j['s'], 40),
      minutes: whole(j['min']),
      stages: whole(j['n']),
    );
  }
}

/// The pictures the groups start with (each group gets one of these, always the same for the same name); the owner can
/// change the picture of a session, or of all those of a group.
const sbgIcons = <String>[
  'game:night-sky',
  'game:lotus',
  'game:moon',
  'game:meditation',
  'game:galaxy',
  'game:sparkles',
  'game:dove',
  'game:crystal-ball',
  'game:third-eye',
  'game:waves',
];

/// The picture a session of [group] starts with.
String sbgDefaultIcon(String group) {
  var h = 0x811c9dc5; // FNV-1a
  for (final c in group.toLowerCase().codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0xffffffff;
  }
  return sbgIcons[h % sbgIcons.length];
}

/// A file to import, and where it was filed.
typedef SbgSource = ({String path, String group, String strength});

/// What an import did: the sessions that were added (or updated), and the files that could not be read, each with why.
typedef SbgImportResult = ({int added, int updated, List<({String file, String reason})> failed, int ignoredParts});
