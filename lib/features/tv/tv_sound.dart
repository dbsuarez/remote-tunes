/// The TV's sound, for the owner to tune at home when the music crackles: how much sound is made at a time, how much is kept
/// ahead, how many notes at once, the sound quality and the way to Android's sound. Kept on the TV; a phone never uses them.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../karaoke/karaoke_engine.dart' show SynthTune;

/// The way the music goes to Android's sound.
enum TvSoundPath {
  /// AAudio, quick to answer (how it was up to 1.0.153). A slow TV box can crackle.
  fast,

  /// AAudio without the hurry: Android picks a safer size.
  steady,

  /// AAudio's power saving: the biggest room, the most steady, a little later.
  saving,

  /// OpenSL ES, Android's older sound: works on boxes where AAudio is poor.
  old,
}

/// One setting: its name on the host's page, its label and help, and its choices as [value, shown].
typedef TvSoundItem = ({String name, String label, String help, List<(Object, String)> choices});

@immutable
class TvSound {
  const TvSound({this.buffer = 0, this.ahead = 4, this.notes = 64, this.rate = 44100, this.path = TvSoundPath.fast});

  /// How much sound is made at a time (samples); 0: Auto, Android picks (as it was up to 1.0.156: FluidSynth's own way to
  /// AAudio takes no size).
  final int buffer;

  /// How many of those are kept ready ahead.
  final int ahead;

  /// The most notes sounding at once.
  final int notes;

  /// Samples a second.
  final int rate;
  final TvSoundPath path;

  /// As it was up to 1.0.156 (the sizes chosen in 1.0.154 to 1.0.156 never reached AAudio).
  static const before = TvSound();

  /// What to try first on a TV box that crackles.
  static const suggested = TvSound(buffer: 1024, ahead: 4, notes: 48, rate: 48000, path: TvSoundPath.steady);

  static const buffers = [0, 256, 512, 1024, 2048, 4096];
  static const aheads = [2, 4, 8];
  static const noteCounts = [32, 48, 64, 96];
  static const rates = [22050, 32000, 44100, 48000];

  /// Auto: FluidSynth's own drivers (paths 0 to 3; OpenSL ES makes 1024 at a time, as before). A size: the three AAudio paths
  /// on our own stream (4 to 6), whose buffer really is [buffer] x [ahead]; Old keeps 2 of [buffer].
  SynthTune get synth => (
        sampleRate: rate,
        bufferSize: buffer == 0 ? 1024 : buffer,
        polyphony: notes,
        periods: ahead,
        path: buffer == 0 || path == TvSoundPath.old ? path.index : 4 + path.index,
      );

  /// How late the music is behind the synthesizer's clock, about (ms): the words wait as long. Auto: Android's own small
  /// room, not counted (as before).
  int get lagMs {
    if (path == TvSoundPath.old) return ((buffer == 0 ? 1024 : buffer) * 2 * 1000 / rate).round();
    if (buffer == 0) return 0;
    return (buffer * ahead * 1000 / rate).round();
  }

  /// Whether [name] does anything with these values (Buffers ahead: not with Auto, nor with Old, which always keeps 2).
  bool uses(String name) => name != 'ahead' || (buffer != 0 && path != TvSoundPath.old);

  static const items = <TvSoundItem>[
    (
      name: 'buffer',
      label: 'Sound buffer',
      help: 'How much music is made at a time. Auto: Android picks, as it was (Old makes 1024). Bigger: steadier, fewer '
          'crackles, the music a little later (the words wait for it). Suggested: 1024; still crackling: 2048 or 4096.',
      choices: [(0, 'Auto'), (256, '256'), (512, '512'), (1024, '1024'), (2048, '2048'), (4096, '4096')],
    ),
    (
      name: 'ahead',
      label: 'Buffers ahead',
      help: 'How many of those are kept ready, so a busy moment on the TV does not run the music dry. More: steadier, a '
          'little later. Not used with Auto, nor with Old (it always keeps 2). Suggested: 4; still crackling: 8.',
      choices: [(2, '2'), (4, '4'), (8, '8')],
    ),
    (
      name: 'notes',
      label: 'Notes at once',
      help: 'The most notes sounding together. Fewer: less work for the TV box (a crackle in busy parts of a song); too few '
          'and notes are cut short. Suggested: 48 (it was 64).',
      choices: [(32, '32'), (48, '48'), (64, '64'), (96, '96')],
    ),
    (
      name: 'rate',
      label: 'Sound quality',
      help: 'Samples a second. 48000 is what most TV boxes play natively (no converting, so no crackle from it). Lower is '
          'less work but duller. Suggested: 48000 (it was 44100); if it still crackles, 32000.',
      choices: [(22050, '22050 (low)'), (32000, '32000'), (44100, '44100 (CD)'), (48000, '48000 (TV)')],
    ),
    (
      name: 'path',
      label: 'Sound path',
      help: 'How the music goes to Android. Fast: quick but tight (how it was). Steady: without the hurry. Saving: power '
          'saving, the most room. Old: Android\'s older sound, for boxes where the others crackle. Suggested: Steady.',
      choices: [('fast', 'Fast'), ('steady', 'Steady'), ('saving', 'Saving'), ('old', 'Old')],
    ),
  ];

  Object valueOf(String name) => switch (name) {
        'buffer' => buffer,
        'ahead' => ahead,
        'notes' => notes,
        'rate' => rate,
        'path' => path.name,
        _ => throw ArgumentError(name),
      };

  /// With [name] set to [value], or null when that is not one of its choices.
  TvSound? withValue(String name, Object? value) {
    final item = items.where((i) => i.name == name).firstOrNull;
    if (item == null || !item.choices.any((c) => c.$1 == value)) return null;
    return TvSound(
      buffer: name == 'buffer' ? value! as int : buffer,
      ahead: name == 'ahead' ? value! as int : ahead,
      notes: name == 'notes' ? value! as int : notes,
      rate: name == 'rate' ? value! as int : rate,
      path: name == 'path' ? TvSoundPath.values.byName(value! as String) : path,
    );
  }

  Map<String, Object> toJson() => {for (final i in items) i.name: valueOf(i.name)};

  /// A value that is not a choice (an older or broken save) stays as before.
  factory TvSound.fromJson(Object? json) {
    var s = TvSound.before;
    if (json is Map) {
      for (final i in items) {
        s = s.withValue(i.name, json[i.name]) ?? s;
      }
    }
    return s;
  }

  @override
  bool operator ==(Object other) =>
      other is TvSound && other.buffer == buffer && other.ahead == ahead && other.notes == notes && other.rate == rate && other.path == path;

  @override
  int get hashCode => Object.hash(buffer, ahead, notes, rate, path);

  @override
  String toString() => 'TvSound(${jsonEncode(toJson())})';
}

/// What the TV and the host's page say about the delay (the same words on both).
String tvSoundLagText(TvSound s) => s.lagMs == 0
    ? 'Auto: Android picks how much is kept ready; the words do not wait.'
    : 'The music now comes about ${s.lagMs} ms after it is made; the words wait for it.';

/// How a TV sounds until its sound settings are changed: the suggested values (they stopped the Mi Box's crackle).
const tvSoundFirst = TvSound.suggested;

/// The TV's sound now. The TV's player listens: a change starts the synthesizer again with it.
final tvSound = ValueNotifier<TvSound>(tvSoundFirst);

const _key = 'tv_sound';

Future<void> loadTvSound() async {
  final saved = (await SharedPreferences.getInstance()).getString(_key);
  if (saved == null) return;
  try {
    tvSound.value = TvSound.fromJson(jsonDecode(saved));
  } catch (_) {}
}

Future<void> setTvSound(TvSound s) async {
  tvSound.value = s;
  await (await SharedPreferences.getInstance()).setString(_key, jsonEncode(s.toJson()));
}

/// What the TV's party menu and the host's page change the sound with. [tryIt] plays the busy passage on the TV (null when it
/// plays, else why not), [stopTry] stops it, [trying] says whether it plays.
class TvSoundControl {
  TvSoundControl({required this.tryIt, required this.stopTry, required this.trying});

  final Future<String?> Function() tryIt;
  final Future<void> Function() stopTry;
  final bool Function() trying;

  /// For the host's page.
  Map<String, Object?> state() => {
        'values': tvSound.value.toJson(),
        'suggested': TvSound.suggested.toJson(),
        'before': TvSound.before.toJson(),
        'lagMs': tvSound.value.lagMs,
        'unused': [for (final i in TvSound.items) if (!tvSound.value.uses(i.name)) i.name],
        'trying': trying(),
        'items': [
          for (final i in TvSound.items)
            {'name': i.name, 'label': i.label, 'help': i.help, 'choices': [for (final c in i.choices) [c.$1, c.$2]]},
        ],
      };

  /// A setting by its name, or "try", "stop", "suggested", "before".
  Future<String?> set(String name, Object? value) async {
    switch (name) {
      case 'try':
        return tryIt();
      case 'stop':
        await stopTry();
        return null;
      case 'suggested':
        await setTvSound(TvSound.suggested);
        return null;
      case 'before':
        await setTvSound(TvSound.before);
        return null;
    }
    final s = tvSound.value.withValue(name, value);
    if (s == null) return 'That cannot be chosen.';
    await setTvSound(s);
    return null;
  }
}

/// A busy passage to hear the TV's sound with: piano chords, strings, bass and drums at once, about 12 seconds.
Uint8List busyTestSong() {
  const tpq = 480;
  final ev = <(int, List<int>)>[];
  void note(int at, int len, int ch, int key, int vel) {
    ev.add((at, [0x90 | ch, key, vel]));
    ev.add((at + len, [0x80 | ch, key, 0]));
  }

  // Programs: piano, strings, bass, brass.
  for (final (ch, p) in [(0, 0), (1, 48), (2, 33), (3, 61)]) {
    ev.add((0, [0xC0 | ch, p]));
  }
  const chords = [
    [60, 64, 67, 72],
    [57, 60, 64, 69],
    [53, 57, 60, 65],
    [55, 59, 62, 67],
  ];
  const bars = 7;
  for (var bar = 0; bar < bars; bar++) {
    final c = chords[bar % 4];
    final at = bar * 4 * tpq;
    // Strings and brass held through the bar.
    for (final k in c) {
      note(at, 4 * tpq - 10, 1, k - 12, 70);
      note(at, 4 * tpq - 10, 3, k, 55);
    }
    for (var s = 0; s < 16; s++) {
      final t = at + s * tpq ~/ 4;
      // Piano chords in sixteenths.
      for (final k in c) {
        note(t, tpq ~/ 4 - 10, 0, k + 12, 80);
      }
      // Hi-hat every sixteenth, kick and snare.
      note(t, 60, 9, 42, 70);
      if (s % 4 == 0) note(t, 100, 9, 36, 110);
      if (s % 8 == 4) note(t, 100, 9, 38, 100);
      // Bass in eighths.
      if (s.isEven) note(t, tpq ~/ 2 - 20, 2, c.first - 24, 100);
    }
  }
  // At the same moment: the instrument first, then the notes that end, then the ones that start.
  int rank(List<int> d) => switch (d[0] & 0xF0) { 0xC0 => 0, 0x80 => 1, _ => 2 };
  ev.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : rank(a.$2).compareTo(rank(b.$2)));
  final track = BytesBuilder();
  void vlq(int v) {
    final bytes = <int>[v & 0x7F];
    while ((v >>= 7) > 0) {
      bytes.insert(0, (v & 0x7F) | 0x80);
    }
    track.add(bytes);
  }

  // 140 beats a minute.
  vlq(0);
  track.add([0xFF, 0x51, 0x03, 0x06, 0x8A, 0x1B]);
  var last = 0;
  for (final (at, data) in ev) {
    vlq(at - last);
    last = at;
    track.add(data);
  }
  vlq(tpq);
  track.add([0xFF, 0x2F, 0x00]);
  final body = track.toBytes();
  return Uint8List.fromList([
    ...ascii.encode('MThd'), 0, 0, 0, 6, 0, 0, 0, 1, tpq >> 8, tpq & 0xFF,
    ...ascii.encode('MTrk'), (body.length >> 24) & 0xFF, (body.length >> 16) & 0xFF, (body.length >> 8) & 0xFF, body.length & 0xFF,
    ...body,
  ]);
}
