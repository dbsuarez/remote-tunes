/// The waiting list kept on the phone, so a party that ended without being ended (the app was closed, updated or stopped by
/// Android) can have its queue back. Ending the party empties the list, and an empty list leaves nothing to bring back.
library;

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'karaoke_reservations.dart';

/// What happens to a kept queue when a party starts.
enum LastQueueMode { ask, always, never }

/// A queue that was kept: when it was last changed and its songs.
class KeptQueue {
  const KeptQueue(this.at, this.entries);

  final DateTime at;
  final List<QueueEntry> entries;
}

abstract final class LastQueue {
  static const key = 'karaoke_last_queue';

  /// Older than this, a kept queue is from another party: it is not offered.
  static const maxAge = Duration(days: 1);

  /// Writes [r] down (an empty list takes the kept one away).
  static Future<void> keep(KaraokeReservations r, {DateTime? now}) async {
    try {
      final p = await SharedPreferences.getInstance();
      final e = r.entries;
      if (e.isEmpty) {
        await p.remove(key);
        return;
      }
      await p.setString(key, jsonEncode({
        'at': (now ?? DateTime.now()).millisecondsSinceEpoch,
        'songs': [for (final x in e) {'p': x.path, if (x.by != null) 'by': x.by, if (x.partner != null) 'w': x.partner, if (x.first) 'f': true}],
      }));
    } catch (_) {}
  }

  /// The kept queue, or null when there is none or it is too old.
  static Future<KeptQueue?> read({DateTime? now}) async {
    try {
      final p = await SharedPreferences.getInstance();
      final text = p.getString(key);
      if (text == null) return null;
      final m = jsonDecode(text) as Map;
      final at = DateTime.fromMillisecondsSinceEpoch(m['at'] as int);
      if ((now ?? DateTime.now()).difference(at) > maxAge) {
        await p.remove(key);
        return null;
      }
      final songs = [
        for (final s in m['songs'] as List)
          if (s is Map && s['p'] is String) (path: s['p'] as String, by: s['by'] as String?, partner: s['w'] as String?, first: s['f'] == true),
      ];
      return songs.isEmpty ? null : KeptQueue(at, songs);
    } catch (_) {
      return null;
    }
  }

  static Future<void> forget() async {
    try {
      await (await SharedPreferences.getInstance()).remove(key);
    } catch (_) {}
  }
}
