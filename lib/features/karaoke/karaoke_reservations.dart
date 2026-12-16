/// The reserved songs: what plays next (the "RES" of the song keypad). In the normal queue it is the order the songs were asked
/// for; in the fair queue the singer who has sung the fewest songs goes first.
library;

import 'package:flutter/foundation.dart';

import 'duet.dart';

/// A waiting song as kept on disk: who asked, their duet partner, and whether it was put first.
typedef QueueEntry = ({String path, String? by, String? partner, bool first});

class KaraokeReservations extends ChangeNotifier {
  final List<String> _items = [];

  /// Who asked for a song (a guest's name), by song.
  final Map<String, String> _by = {};

  /// The songs put first (FIRST): they go before all others, in either queue.
  final Set<String> _firsts = {};

  /// Fair queue: those who sang fewer songs go first (ties: the earlier reservation). Normal: strictly in the order asked.
  bool fair = false;

  /// How many songs a singer has sung (the host is null). Used by the fair queue.
  int Function(String? singer)? sungBy;

  /// Who sings the song that was taken from the list last (null: the host, or not known).
  String? nowBy;

  /// The melody chosen for the song taken from the list last (see [melodyOf]).
  bool? nowMelody;

  /// The song [nowBy] is about (the singer is only believed for this song).
  String? nowPath;

  /// Who reserved [path] (null: the host).
  String? singerOf(String path) => _by[path];

  /// Who sings [path] with the one who reserved it (null: no duet). See duet.dart.
  final Map<String, String> _with = {};
  String? partnerOf(String path) => _with[path];

  /// Who sings [path], as shown: the one who reserved it ([host] for the host), and their partner in a duet ("Ana & Ben").
  String whoOf(String path, String host) {
    final by = _by[path] ?? host, partner = _with[path];
    return partner == null ? by : duetName(by, partner);
  }

  /// The partner of the song taken from the list last (with [nowBy]).
  String? nowWith;

  /// Whether a waiting song is to be sung with the guide melody (true), without it (false), or as the setting says (null).
  final Map<String, bool> _melody = {};
  bool? melodyOf(String path) => _melody[path];

  /// Chooses the melody for a waiting song (null: as the setting says).
  void setMelody(String path, bool? on) {
    if (!_items.contains(path) || _melody[path] == on) return;
    on == null ? _melody.remove(path) : _melody[path] = on;
    notifyListeners();
  }

  /// Makes [path] a duet with [partner] (empty or null: sung alone again).
  void setPartner(String path, String? partner) {
    final name = partner?.trim() ?? '';
    if (!_items.contains(path) || (_with[path] ?? '') == name) return;
    name.isEmpty ? _with.remove(path) : _with[path] = name;
    notifyListeners();
  }

  /// Changes the way the queue is ordered (the list shown follows at once).
  void setFair(bool value, {int Function(String? singer)? sungBy}) {
    if (value == fair && sungBy == null) return;
    fair = value;
    if (sungBy != null) this.sungBy = sungBy;
    notifyListeners();
  }

  /// The order the songs will be sung in.
  List<String> get _ordered {
    if (!fair || _items.length < 2) return _items;
    final sung = sungBy ?? (_) => 0;
    final at = {for (var i = 0; i < _items.length; i++) _items[i]: i};
    final sorted = [..._items];
    sorted.sort((a, b) {
      final fa = _firsts.contains(a), fb = _firsts.contains(b);
      if (fa != fb) return fa ? -1 : 1;
      final c = sung(_by[a]).compareTo(sung(_by[b]));
      return c != 0 ? c : at[a]!.compareTo(at[b]!);
    });
    return sorted;
  }

  /// The reserved songs, the next one first.
  List<String> get items => List.unmodifiable(_ordered);

  int get length => _items.length;
  bool get isEmpty => _items.isEmpty;

  /// The song that plays next, or null.
  String? get next => _items.isEmpty ? null : _ordered.first;

  /// Puts [path] at the end. Returns its place in the list (1 is next), or 0 when it was reserved already (nothing changes).
  /// [melody]: the singer's choice of the guide melody, kept with the song before anyone hears of it (nothing playing: the stage
  /// takes the song at once, while it is told).
  int reserve(String path, {String? by, bool? melody}) {
    if (_items.contains(path)) return 0;
    _items.add(path);
    if (by != null) _by[path] = by;
    if (melody != null) _melody[path] = melody;
    notifyListeners();
    return _ordered.indexOf(path) + 1;
  }

  /// Puts [path] first (it is moved there when it was reserved already).
  void reserveFirst(String path, {String? by}) {
    _items.remove(path);
    _items.insert(0, path);
    _firsts.add(path);
    if (by != null) _by[path] = by;
    notifyListeners();
  }

  void _drop(String path) {
    _items.remove(path);
    _firsts.remove(path);
  }

  /// Takes the next song out of the list and gives it (null when there is none).
  String? takeNext() {
    final path = next;
    if (path == null) return null;
    _drop(path);
    nowBy = _by.remove(path);
    nowWith = _with.remove(path);
    nowMelody = _melody.remove(path);
    nowPath = path;
    notifyListeners();
    return path;
  }

  /// Takes [path] out when it is reserved (a song played by hand that was waiting).
  void forget(String path) {
    if (_items.contains(path)) {
      _drop(path);
      nowBy = _by.remove(path);
      nowWith = _with.remove(path);
      nowMelody = _melody.remove(path);
      nowPath = path;
      notifyListeners();
    }
  }

  /// Takes out the song at [index] of the list as it is shown.
  void removeAt(int index) {
    final shown = _ordered;
    if (index < 0 || index >= shown.length) return;
    final path = shown[index];
    _drop(path);
    _by.remove(path);
    _with.remove(path);
    _melody.remove(path);
    notifyListeners();
  }

  /// Moves the song at [index] one place up (the normal queue only: the fair queue decides the order itself).
  void moveUp(int index) {
    if (fair || index <= 0 || index >= _items.length) return;
    final path = _items.removeAt(index);
    _items.insert(index - 1, path);
    notifyListeners();
  }

  /// Moves [path] one place earlier ([dir] -1) or later (1) among the songs [by] has waiting (a guest orders their own songs, not
  /// other people's). Returns false when it is not that guest's song or it cannot go that way.
  bool moveOwn(String path, int dir, String by) {
    if (_by[path] != by || !_items.contains(path)) return false;
    final own = [for (final p in _items) if (_by[p] == by) p];
    final at = own.indexOf(path);
    final to = at + (dir < 0 ? -1 : 1);
    if (to < 0 || to >= own.length) return false;
    final a = _items.indexOf(path), b = _items.indexOf(own[to]);
    _items[a] = own[to];
    _items[b] = path;
    notifyListeners();
    return true;
  }

  /// How many songs [singer] has waiting (the host is null).
  int waitingOf(String? singer) => _items.where((p) => _by[p] == singer).length;

  /// A singer goes by another name now: their songs go with them.
  void renameSinger(String from, String to) {
    var changed = false;
    for (final e in _by.entries.toList()) {
      if (e.value == from) {
        _by[e.key] = to;
        changed = true;
      }
    }
    for (final e in _with.entries.toList()) {
      if (e.value == from) {
        _with[e.key] = to;
        changed = true;
      }
    }
    if (nowWith == from) nowWith = to;
    if (nowBy == from) {
      nowBy = to;
      changed = true;
    }
    if (changed) notifyListeners();
  }

  /// The waiting songs in the order they were asked for, with who asked (and with whom) and whether they were put first (to be kept on disk).
  List<QueueEntry> get entries => [for (final p in _items) (path: p, by: _by[p], partner: _with[p], first: _firsts.contains(p))];

  /// Puts kept [entries] back behind what is waiting now, those that were put first in front (songs waiting already are left as
  /// they are). Returns how many came back.
  int putBack(Iterable<QueueEntry> entries) {
    var n = 0, front = 0;
    for (final e in entries) {
      if (_items.contains(e.path)) continue;
      // One that was put first goes before what waits now (as FIRST would put it), in the order it had.
      e.first ? _items.insert(front++, e.path) : _items.add(e.path);
      if (e.by != null) _by[e.path] = e.by!;
      if (e.partner != null) _with[e.path] = e.partner!;
      if (e.first) _firsts.add(e.path);
      n++;
    }
    if (n > 0) notifyListeners();
    return n;
  }

  void clear() {
    if (_items.isEmpty) return;
    _items.clear();
    _by.clear();
    _with.clear();
    _melody.clear();
    _firsts.clear();
    notifyListeners();
  }
}
