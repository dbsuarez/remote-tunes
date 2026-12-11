/// What the backup keeps of the app's small settings store (shared preferences): the Tube-oke lists, the karaoke playlists, the
/// keys songs were sung in, and the settings of karaoke, the party and Ambience. Keys, codes and pairings are never in it.
library;

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../karaoke/karaoke_playlists.dart';
import '../karaoke/key_memory.dart';
import '../karaoke/party_history.dart';
import '../youtube/youtube_lists.dart';

/// The owner's own lists: they go with the playlists, not with the settings.
const _lists = {ytListsKey, ytTitlesKey, KaraokePlaylists.prefsKey, keyMemoryKey};

const _settings = {'rt.youtube.browser', 'rt.youtube.shuffle', 'rt.youtube.repeat'};
const _settingPrefixes = ['karaoke_', 'party_', 'lyric_stage_', 'ambience_'];

/// Only means something on the phone it was written on.
const _never = {'party_bgv_last'};

bool isBackedUpList(String key) => _lists.contains(key);

bool isBackedUpPref(String key) =>
    !_lists.contains(key) && !_never.contains(key) && (_settings.contains(key) || _settingPrefixes.any(key.startsWith));

/// What there is to keep.
Map<String, Object> readBackupPrefs(SharedPreferences prefs, {required bool lists, required bool settings}) => {
      for (final key in prefs.getKeys())
        if ((lists && isBackedUpList(key)) || (settings && isBackedUpPref(key)))
          if (prefs.get(key) case final Object value) key: value,
    };

/// Puts them back. Lists are joined to this phone's (nothing is taken out of one); settings are replaced.
Future<({int lists, int settings})> restoreBackupPrefs(SharedPreferences prefs, Map<String, Object> saved, {required bool settings}) async {
  var lists = 0, applied = 0;
  if (saved[ytListsKey] case final String text) lists += await _tubeOke(prefs, text);
  for (final key in [ytTitlesKey, keyMemoryKey]) {
    if (saved[key] case final String text) await _joinMap(prefs, key, text);
  }
  if (saved[KaraokePlaylists.prefsKey] case final String text) lists += await _karaoke(text);
  if (settings) {
    for (final MapEntry(:key, :value) in saved.entries) {
      if (!isBackedUpPref(key)) continue;
      // The scores of past parties: joined, so those made since are not lost.
      if (key == partyHistoryKey && value is String) {
        await prefs.setString(key, PartyHistory.join(prefs.getString(key), value));
        applied++;
        continue;
      }
      final here = prefs.get(key);
      // A value of another kind would break the screen that reads it.
      if (here != null && !_sameKind(here, value)) continue;
      switch (value) {
        case final bool v:
          await prefs.setBool(key, v);
        case final int v:
          await prefs.setInt(key, v);
        case final double v:
          await prefs.setDouble(key, v);
        case final String v:
          await prefs.setString(key, v);
        default:
          continue;
      }
      applied++;
    }
  }
  return (lists: lists, settings: applied);
}

bool _sameKind(Object a, Object b) => (a is bool && b is bool) || (a is int && b is int) || (a is double && b is double) || (a is String && b is String);

Future<int> _tubeOke(SharedPreferences prefs, String text) async {
  var taken = 0;
  final all = ytListsFrom(prefs.getString(ytListsKey)).toList();
  for (final theirs in ytListsFrom(text)) {
    final at = all.indexWhere((l) => l.name == theirs.name);
    if (at < 0) {
      all.add(theirs);
      taken++;
      continue;
    }
    final have = all[at].videos.toSet();
    final more = [for (final v in theirs.videos) if (have.add(v)) v];
    if (more.isEmpty) continue;
    // It is not the same as the YouTube playlist it came from any more.
    all[at] = YtList(name: all[at].name, videos: [...all[at].videos, ...more]);
    taken++;
  }
  if (taken > 0) await saveYtLists(prefs, all);
  return taken;
}

Future<int> _karaoke(String text) async {
  final Object? saved;
  try {
    saved = jsonDecode(text);
  } catch (_) {
    return 0;
  }
  if (saved is! List) return 0;
  var taken = 0;
  final mine = KaraokePlaylists();
  await mine.load();
  for (final e in saved) {
    final theirs = KaraokePlaylist.fromJson(e);
    if (theirs == null) continue;
    final same = mine.lists.where((l) => l.name.toLowerCase() == theirs.name.toLowerCase()).firstOrNull;
    if (same == null) {
      if (await mine.create(theirs.name, theirs.songs) != null) taken++;
    } else if (await mine.add(same.id, theirs.songs) > 0) {
      taken++;
    }
  }
  mine.dispose();
  return taken;
}

/// Adds what this phone does not have to a map kept as JSON.
Future<void> _joinMap(SharedPreferences prefs, String key, String text) async {
  Map<String, Object?> read(String? s) {
    try {
      return (jsonDecode(s ?? '{}') as Map).cast<String, Object?>();
    } catch (_) {
      return {};
    }
  }

  final joined = {...read(text), ...read(prefs.getString(key))};
  if (joined.isNotEmpty) await prefs.setString(key, jsonEncode(joined));
}
