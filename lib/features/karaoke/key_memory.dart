/// The key and the speed songs were sung at, kept so the next time starts there: per song, or per singer. A small JSON map in the
/// app's settings; a song or singer at the normal key and speed is not kept at all.
library;

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'party_rules.dart' show KeyMemoryMode;

const keyMemoryKey = 'party_key_memory';
const _most = 400;

class KeyMemory {
  static String _id(KeyMemoryMode mode, String song, String singer) => mode == KeyMemoryMode.song ? 'song:$song' : 'singer:${singer.toLowerCase()}';

  static Future<Map<String, dynamic>> _read() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(keyMemoryKey);
      final m = raw == null ? null : jsonDecode(raw);
      return m is Map<String, dynamic> ? m : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  /// What was kept for this song or singer (null: nothing, or the memory is off).
  static Future<({int key, double tempo})?> recall(KeyMemoryMode mode, {required String song, required String singer}) async {
    if (mode == KeyMemoryMode.off) return null;
    final e = (await _read())[_id(mode, song, singer)];
    if (e is! Map) return null;
    final k = e['k'], t = e['t'];
    return (key: k is num ? k.toInt() : 0, tempo: t is num ? t.toDouble() : 1.0);
  }

  static Future<void> save(KeyMemoryMode mode, {required String song, required String singer, required int key, required double tempo}) async {
    if (mode == KeyMemoryMode.off) return;
    final all = await _read();
    final id = _id(mode, song, singer);
    all.remove(id);
    if (key != 0 || (tempo - 1).abs() > 0.001) {
      all[id] = {'k': key, 't': double.parse(tempo.toStringAsFixed(2))};
    }
    // Only the latest ones stay.
    while (all.length > _most) {
      all.remove(all.keys.first);
    }
    try {
      await (await SharedPreferences.getInstance()).setString(keyMemoryKey, jsonEncode(all));
    } catch (_) {}
  }
}
