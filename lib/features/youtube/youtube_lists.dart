/// Lists of YouTube videos the screen offers, kept on this phone. A build made on the owner's computer may carry some
/// (assets/local, never committed); once seen they are kept, whatever later builds carry.
library;

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class YtList {
  const YtList({required this.name, required this.videos, this.playlist});

  final String name;
  final List<String> videos;

  /// The YouTube playlist these came from, if they did: its link then plays them even without a key.
  final String? playlist;

  Map<String, Object?> toJson() => {'name': name, 'videos': videos, if (playlist != null) 'playlist': playlist};
}

const _kLists = 'rt.youtube.lists';

Future<String?> bundledYtLists() async {
  try {
    return await rootBundle.loadString('assets/local/youtube_lists.json');
  } catch (_) {
    return null;
  }
}

List<YtList> _read(String? json) {
  if (json == null) return const [];
  try {
    return [
      for (final l in (jsonDecode(json) as Map)['lists'] as List)
        YtList(name: l['name'] as String, videos: (l['videos'] as List).cast<String>(), playlist: l['playlist'] as String?),
    ];
  } catch (_) {
    return const [];
  }
}

Future<List<YtList>> loadYtLists(SharedPreferences prefs, {Future<String?> Function() bundled = bundledYtLists}) async {
  final byName = {for (final l in _read(prefs.getString(_kLists))) l.name: l};
  final had = byName.length;
  for (final l in _read(await bundled())) {
    byName.putIfAbsent(l.name, () => l);
  }
  final all = byName.values.toList();
  if (all.length != had) await saveYtLists(prefs, all);
  return all;
}

Future<void> saveYtLists(SharedPreferences prefs, List<YtList> lists) =>
    prefs.setString(_kLists, jsonEncode({'lists': [for (final l in lists) l.toJson()]}));
