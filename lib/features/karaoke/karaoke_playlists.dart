/// Playlists of karaoke songs: a name and the songs (the paths of their files) in the order they play. Kept on this phone
/// (the songs are files, not part of the music library, so they have lists of their own).
library;

import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The order a whole playlist goes into the queue in: as it is listed, shuffled, or A to Z by title.
enum AddOrder { listed, shuffle, az }

/// [songs] in [order] ([titleOf] gives the title to sort A to Z by).
List<String> inAddOrder(List<String> songs, AddOrder order, String Function(String path) titleOf, [Random? random]) {
  final out = [...songs];
  switch (order) {
    case AddOrder.listed:
      break;
    case AddOrder.shuffle:
      out.shuffle(random);
    case AddOrder.az:
      final t = {for (final p in out) p: titleOf(p).toLowerCase()};
      out.sort((a, b) => t[a]!.compareTo(t[b]!));
  }
  return out;
}

class KaraokePlaylist {
  const KaraokePlaylist({required this.id, required this.name, this.songs = const []});

  final String id;
  final String name;

  /// The paths of the song files, in the order they play.
  final List<String> songs;

  KaraokePlaylist copyWith({String? name, List<String>? songs}) => KaraokePlaylist(id: id, name: name ?? this.name, songs: songs ?? this.songs);

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'songs': songs};

  static KaraokePlaylist? fromJson(Object? j) {
    if (j is! Map || j['id'] is! String || j['name'] is! String) return null;
    final songs = j['songs'] is List ? [for (final p in j['songs'] as List) if (p is String && p.isNotEmpty && p.length < 1000) p] : <String>[];
    final name = (j['name'] as String).trim();
    if (name.isEmpty) return null;
    return KaraokePlaylist(id: j['id'] as String, name: name.length > 80 ? name.substring(0, 80) : name, songs: songs.length > KaraokePlaylists.mostSongs ? songs.sublist(0, KaraokePlaylists.mostSongs) : songs);
  }
}

class KaraokePlaylists extends ChangeNotifier {
  KaraokePlaylists({String Function()? newId}) : _newId = newId ?? (() => DateTime.now().microsecondsSinceEpoch.toRadixString(36));

  static const mostLists = 100;
  static const mostSongs = 2000;
  static const prefsKey = 'karaoke_playlists';

  final String Function() _newId;
  List<KaraokePlaylist> _lists = const [];
  bool _loaded = false;

  List<KaraokePlaylist> get lists => _lists;
  bool get loaded => _loaded;

  KaraokePlaylist? byId(String id) => _lists.where((l) => l.id == id).firstOrNull;

  Future<void> load() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(prefsKey);
      if (raw != null) {
        final j = jsonDecode(raw);
        if (j is List) _lists = [for (final e in j) if (KaraokePlaylist.fromJson(e) case final l?) l].take(mostLists).toList();
      }
    } catch (_) {}
    _loaded = true;
    notifyListeners();
  }

  Future<void> _save() async {
    notifyListeners();
    try {
      await (await SharedPreferences.getInstance()).setString(prefsKey, jsonEncode([for (final l in _lists) l.toJson()]));
    } catch (_) {}
  }

  /// Makes a playlist (with [songs] in it to begin with) and gives it. Null when there are too many.
  Future<KaraokePlaylist?> create(String name, [Iterable<String> songs = const []]) async {
    final n = name.trim();
    if (n.isEmpty || _lists.length >= mostLists) return null;
    final list = KaraokePlaylist(id: _newId(), name: n.length > 80 ? n.substring(0, 80) : n, songs: _dedupe(songs));
    _lists = [..._lists, list];
    await _save();
    return list;
  }

  List<String> _dedupe(Iterable<String> songs) {
    final seen = <String>{};
    return [for (final s in songs) if (seen.add(s)) s].take(mostSongs).toList();
  }

  Future<void> rename(String id, String name) async {
    final n = name.trim();
    if (n.isEmpty) return;
    _lists = [for (final l in _lists) l.id == id ? l.copyWith(name: n.length > 80 ? n.substring(0, 80) : n) : l];
    await _save();
  }

  Future<void> delete(String id) async {
    _lists = [for (final l in _lists) if (l.id != id) l];
    await _save();
  }

  /// Adds songs at the end (those already in it are left out). Gives how many were added.
  Future<int> add(String id, Iterable<String> songs) async {
    final list = byId(id);
    if (list == null) return 0;
    final have = list.songs.toSet();
    final fresh = [for (final s in _dedupe(songs)) if (!have.contains(s)) s];
    final room = mostSongs - list.songs.length;
    final added = fresh.take(room < 0 ? 0 : room).toList();
    if (added.isEmpty) return 0;
    _lists = [for (final l in _lists) l.id == id ? l.copyWith(songs: [...l.songs, ...added]) : l];
    await _save();
    return added.length;
  }

  Future<void> remove(String id, String song) async {
    _lists = [for (final l in _lists) l.id == id ? l.copyWith(songs: [for (final s in l.songs) if (s != song) s]) : l];
    await _save();
  }

  /// Moves the song at [from] to the place [to] (as a list's drag does: [to] counts the list before the song is taken out).
  Future<void> move(String id, int from, int to) async {
    final list = byId(id);
    if (list == null || from < 0 || from >= list.songs.length) return;
    final songs = [...list.songs];
    final item = songs.removeAt(from);
    final at = (to > from ? to - 1 : to).clamp(0, songs.length);
    songs.insert(at, item);
    _lists = [for (final l in _lists) l.id == id ? l.copyWith(songs: songs) : l];
    await _save();
  }
}
