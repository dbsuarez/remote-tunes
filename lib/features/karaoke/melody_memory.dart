/// The guide melody (the instrument that plays the tune that is sung): whether songs start with it, and the melody instruments
/// chosen by hand for a song whose own guess was wrong.
library;

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Karaoke settings > Melody: songs start with the guide melody playing (on, the default) or without it.
const karaokeMelodyKey = 'karaoke_melody';

Future<bool> melodyAtStart() async {
  try {
    return (await SharedPreferences.getInstance()).getBool(karaokeMelodyKey) ?? true;
  } catch (_) {
    return true;
  }
}

Future<void> setMelodyAtStart(bool on) async {
  try {
    await (await SharedPreferences.getInstance()).setBool(karaokeMelodyKey, on);
  } catch (_) {}
}

/// Songs written louder than usual are turned down to the usual loudness (MidiFile.evenGain). On unless turned off.
const evenLoudnessKey = 'karaoke_even_loudness';

Future<bool> evenLoudness() async {
  try {
    return (await SharedPreferences.getInstance()).getBool(evenLoudnessKey) ?? true;
  } catch (_) {
    return true;
  }
}

Future<void> setEvenLoudness(bool on) async {
  try {
    await (await SharedPreferences.getInstance()).setBool(evenLoudnessKey, on);
  } catch (_) {}
}

/// How loud the guide melody can be, in % of the song's own: each tap of a melody button goes to the next, and 100 to 0.
const melodyLevels = [0, 25, 50, 75, 100];

/// The level after [level] (100: back to 0).
int nextMelodyLevel(int level) => melodyLevels.firstWhere((l) => l > level, orElse: () => 0);

/// A level as shown on the buttons.
String melodyLevelLabel(int level) => '$level%';

const melodyMemoryKey = 'karaoke_melody_channels';
const _most = 400;

/// The melody instruments (channels 0 to 15) chosen for a song, by the song's path.
class MelodyMemory {
  static Future<Map<String, dynamic>> _read() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(melodyMemoryKey);
      final m = raw == null ? null : jsonDecode(raw);
      return m is Map<String, dynamic> ? m : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  /// The channels chosen for [song] (null: none chosen, the song's own guess is used).
  static Future<Set<int>?> recall(String song) async {
    final e = (await _read())[song];
    if (e is! List) return null;
    return {for (final c in e) if (c is num && c >= 0 && c < 16) c.toInt()};
  }

  /// Keeps [channels] for [song] (null: forget, back to the guess).
  static Future<void> save(String song, Set<int>? channels) async {
    final all = await _read();
    all.remove(song);
    if (channels != null) all[song] = (channels.toList()..sort());
    while (all.length > _most) {
      all.remove(all.keys.first);
    }
    try {
      await (await SharedPreferences.getInstance()).setString(melodyMemoryKey, jsonEncode(all));
    } catch (_) {}
  }
}
