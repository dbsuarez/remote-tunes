/// The songs guests saved with the star. Their own phone keeps them, but only for the address of this host; so the host keeps
/// a copy of each list, to give back when the address changes, and finds the songs of a list that comes from another host,
/// where they have other numbers.
library;

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'party_server.dart' show PartySong;

/// A list of a guest, as their page sends it (title, artist, and a number or a video).
typedef SavedList = ({String id, String name, List<Map<String, Object?>> songs, int at});

class PartySaved {
  PartySaved({required this.byNumber, this.songs, this.onDisk = true});

  final PartySong? Function(int number) byNumber;

  /// All the songs of the host (null: only the numbers are looked at).
  final List<PartySong> Function()? songs;

  /// Whether the lists outlive the app.
  final bool onDisk;

  // Not under karaoke_ or party_: those go in the backup, and other people's lists need not.
  static const _prefsKey = 'guests_saved';
  static const mostLists = 40, mostSongs = 300;

  Map<String, SavedList>? _lists;

  static String _plain(String s) => s.toLowerCase().replaceAll(RegExp(r"['’]"), '').replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ').trim();

  /// The words of an artist in no order ("Ana & Ben" is "Ben, Ana").
  static String _artist(String s) => (_plain(s).split(' ')..sort()).join(' ');

  static bool _same(PartySong song, String title, String artist) => _plain(song.title) == _plain(title) && _artist(song.artist) == _artist(artist);

  /// The numbers the songs have here (0: this host does not have it). The number each had is tried first: it is the same
  /// nearly always, and only the others are looked for among all the songs.
  List<int> numbersOf(List<Map<String, Object?>> list) {
    final numbers = List.filled(list.length, 0);
    final lost = <String, List<int>>{};
    for (var i = 0; i < list.length; i++) {
      final title = list[i]['title'] as String, artist = list[i]['artist'] as String;
      final n = list[i]['number'] as int? ?? 0;
      final same = n > 0 ? byNumber(n) : null;
      if (same != null && _same(same, title, artist)) {
        numbers[i] = n;
      } else {
        (lost[title.toLowerCase()] ??= []).add(i);
      }
    }
    if (lost.isEmpty) return numbers;
    for (final s in songs?.call() ?? const <PartySong>[]) {
      for (final i in lost[s.title.trim().toLowerCase()] ?? const <int>[]) {
        if (numbers[i] == 0 && _artist(s.artist) == _artist(list[i]['artist'] as String)) numbers[i] = s.number;
      }
    }
    return numbers;
  }

  static String _clip(Object? v, int most) {
    final s = v is String ? v.trim() : '';
    return s.length > most ? s.substring(0, most) : s;
  }

  static final _video = RegExp(r'^[\w-]{11}$');

  /// The songs of a list that make sense.
  static List<Map<String, Object?>> clean(Object? songs) => [
        if (songs is List)
          for (final s in songs.take(mostSongs))
            if (s is Map && _clip(s['title'], 200).isNotEmpty)
              {
                if (s['number'] case final int n when n > 0) 'number': n,
                if (s['video'] case final String v when _video.hasMatch(v)) 'video': v,
                'title': _clip(s['title'], 200),
                'artist': _clip(s['artist'], 200),
                if (s['at'] case final int at) 'at': at,
                if (s['times'] case final int times when times > 0) 'times': times,
              },
      ];

  Future<Map<String, SavedList>> _load() async {
    if (_lists case final known?) return known;
    final lists = <String, SavedList>{};
    if (onDisk) {
      try {
        final text = (await SharedPreferences.getInstance()).getString(_prefsKey);
        for (final e in (jsonDecode(text ?? '{}') as Map).entries) {
          final m = e.value as Map;
          lists['${e.key}'] = (id: '${e.key}', name: '${m['name']}', songs: clean(m['songs']), at: m['at'] as int);
        }
      } catch (_) {/* what cannot be read is left out */}
    }
    return _lists ??= lists;
  }

  /// Keeps the list of a guest (an empty one is taken away).
  Future<void> keep(String id, String name, Object? songs, {DateTime? now}) async {
    if (!RegExp(r'^[a-z0-9]{8,40}$').hasMatch(id)) return;
    final lists = await _load();
    final list = clean(songs);
    lists.remove(id);
    if (list.isNotEmpty) lists[id] = (id: id, name: name, songs: list, at: (now ?? DateTime.now()).millisecondsSinceEpoch);
    while (lists.length > mostLists) {
      lists.remove(lists.keys.first); // the one longest not changed
    }
    await _write(lists);
  }

  Future<void> _write(Map<String, SavedList> lists) async {
    if (!onDisk) return;
    try {
      await (await SharedPreferences.getInstance()).setString(_prefsKey, jsonEncode({for (final l in lists.values) l.id: {'name': l.name, 'songs': l.songs, 'at': l.at}}));
    } catch (_) {/* their own phone has it still */}
  }

  /// All the lists kept, the longest not changed first (to take them to another phone).
  Future<List<SavedList>> all() async => [...(await _load()).values];

  /// Takes the lists of another phone. One that is here already keeps whichever is newer; when there are too many, those
  /// longest not changed go. Gives how many were taken.
  Future<int> addAll(Iterable<SavedList> more) async {
    final lists = await _load();
    var taken = 0;
    for (final l in more) {
      if (!RegExp(r'^[a-z0-9]{8,40}$').hasMatch(l.id) || l.name.trim().isEmpty) continue;
      final songs = clean(l.songs);
      final have = lists[l.id];
      if (songs.isEmpty || (have != null && have.at >= l.at)) continue;
      lists.remove(l.id);
      lists[l.id] = (id: l.id, name: l.name.trim(), songs: songs, at: l.at);
      taken++;
    }
    final sorted = lists.values.toList()..sort((a, b) => a.at.compareTo(b.at));
    lists
      ..clear()
      ..addEntries([for (final l in sorted.skip(sorted.length > mostLists ? sorted.length - mostLists : 0)) MapEntry(l.id, l)]);
    await _write(lists);
    return taken;
  }

  /// Forgets all the lists.
  Future<void> clear() async {
    _lists = {};
    if (onDisk) await (await SharedPreferences.getInstance()).remove(_prefsKey);
  }

  /// The name without the number a second guest of that name gets.
  static String _base(String name) => name.toLowerCase().replaceFirst(RegExp(r' \d+$'), '');

  /// All the lists kept under the name of a guest, the newest first.
  Future<List<SavedList>> allOf(String name) async =>
      [for (final l in (await _load()).values) if (_base(l.name) == _base(name)) l]..sort((a, b) => b.at.compareTo(a.at));

  /// The newest list kept under the name of a guest (null: none).
  Future<SavedList?> of(String name) async {
    SavedList? best;
    for (final l in (await _load()).values) {
      if (_base(l.name) == _base(name) && (best == null || l.at >= best.at)) best = l;
    }
    return best;
  }
}
