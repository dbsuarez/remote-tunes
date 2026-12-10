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

const ytListsKey = 'rt.youtube.lists';

/// Where the names and channels of videos already looked up are kept: `{id: [title, channel]}`.
const ytTitlesKey = 'rt.youtube.titles';

const ytListsFileName = 'remotetunes-youtube-lists.json';

Future<String?> bundledYtLists() async {
  try {
    // Not through the bundle's cache: it would keep the failure, and hand it to whoever looks next.
    return await rootBundle.loadString('assets/local/youtube_lists.json', cache: false);
  } catch (_) {
    return null;
  }
}

/// The lists in such a text (none when it is not one).
List<YtList> ytListsFrom(String? json) {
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
  final byName = {for (final l in ytListsFrom(prefs.getString(ytListsKey))) l.name: l};
  final had = byName.length;
  for (final l in ytListsFrom(await bundled())) {
    byName.putIfAbsent(l.name, () => l);
  }
  final all = byName.values.toList();
  if (all.length != had) await saveYtLists(prefs, all);
  return all;
}

Future<void> saveYtLists(SharedPreferences prefs, List<YtList> lists) =>
    prefs.setString(ytListsKey, jsonEncode({'lists': [for (final l in lists) l.toJson()]}));

Map<String, Object?> _titles(String? json) {
  try {
    return (jsonDecode(json ?? '{}') as Map).cast<String, Object?>();
  } catch (_) {
    return {};
  }
}

/// The lists, with the names this phone knows for their videos, as one file for another phone.
Uint8List exportYtLists(SharedPreferences prefs, List<YtList> lists) {
  final known = _titles(prefs.getString(ytTitlesKey));
  final wanted = {for (final l in lists) ...l.videos};
  return utf8.encode(jsonEncode({
    'lists': [for (final l in lists) l.toJson()],
    'titles': {for (final id in wanted) if (known[id] != null) id: known[id]},
  }));
}

/// Takes in such a file: its lists join this phone's (one of the same name is replaced). Null: it is not one.
Future<({List<YtList> lists, int taken})?> importYtLists(SharedPreferences prefs, List<YtList> have, Uint8List bytes) async {
  final String json;
  try {
    json = utf8.decode(bytes);
  } catch (_) {
    return null;
  }
  final found = ytListsFrom(json);
  if (found.isEmpty) return null;
  final byName = {for (final l in have) l.name: l, for (final l in found) l.name: l};
  final all = byName.values.toList();
  await saveYtLists(prefs, all);
  Object? names;
  try {
    names = (jsonDecode(json) as Map)['titles'];
  } catch (_) {}
  if (names is Map) {
    await prefs.setString(ytTitlesKey, jsonEncode({..._titles(prefs.getString(ytTitlesKey)), ...names.cast<String, Object?>()}));
  }
  return (lists: all, taken: found.length);
}

// ---- The owner's own lists: every change gives the new set of lists. A list that is changed no longer follows the
// YouTube playlist it came from (it is the owner's now). ----

YtList _changed(YtList l, List<String> videos) => YtList(name: l.name, videos: videos);

/// A name not taken yet: [wanted], or with a number after it.
String freeYtName(List<YtList> lists, String wanted) {
  final base = wanted.trim().isEmpty ? 'New list' : wanted.trim();
  var name = base;
  for (var n = 2; lists.any((l) => l.name == name); n++) {
    name = '$base ($n)';
  }
  return name;
}

/// A new list, or one of that name replaced.
List<YtList> withYtList(List<YtList> lists, YtList list) =>
    lists.any((l) => l.name == list.name) ? [for (final l in lists) l.name == list.name ? list : l] : [...lists, list];

/// [id] at the end of the list [name] (made if there is none). Nothing changes if it is in it already.
List<YtList> withYtVideo(List<YtList> lists, String name, String id) {
  final at = lists.indexWhere((l) => l.name == name);
  if (at < 0) return [...lists, YtList(name: name, videos: [id])];
  if (lists[at].videos.contains(id)) return lists;
  return [for (var i = 0; i < lists.length; i++) i == at ? _changed(lists[i], [...lists[i].videos, id]) : lists[i]];
}

List<YtList> withoutYtVideo(List<YtList> lists, String name, int index) => [
      for (final l in lists)
        if (l.name == name && index >= 0 && index < l.videos.length) _changed(l, [...l.videos]..removeAt(index)) else l,
    ];

/// The video at [from] moved to [to] (a position in the list as it is after it is taken out).
List<YtList> movedYtVideo(List<YtList> lists, String name, int from, int to) => [
      for (final l in lists)
        if (l.name == name && from >= 0 && from < l.videos.length && to >= 0 && to < l.videos.length)
          _changed(l, _moved(l.videos, from, to))
        else
          l,
    ];

List<String> _moved(List<String> videos, int from, int to) {
  final all = [...videos];
  all.insert(to, all.removeAt(from));
  return all;
}

/// The list [from] under another name (nothing changes if the name is taken or empty).
List<YtList> renamedYtList(List<YtList> lists, String from, String to) {
  final name = to.trim();
  if (name.isEmpty || (name != from && lists.any((l) => l.name == name))) return lists;
  return [for (final l in lists) l.name == from ? YtList(name: name, videos: l.videos, playlist: l.playlist) : l];
}

List<YtList> withoutYtList(List<YtList> lists, String name) => [for (final l in lists) if (l.name != name) l];
