/// The reserved songs: what plays next, in the order it was asked for (the "RES" of the song keypad).
library;

import 'package:flutter/foundation.dart';

class KaraokeReservations extends ChangeNotifier {
  final List<String> _items = [];

  /// Who asked for a song (a guest's name), by song.
  final Map<String, String> _by = {};

  /// Who sings the song that was taken from the list last (null: the host, or not known).
  String? nowBy;

  /// The song [nowBy] is about (the singer is only believed for this song).
  String? nowPath;

  /// Who reserved [path] (null: the host).
  String? singerOf(String path) => _by[path];

  /// The reserved songs, the next one first.
  List<String> get items => List.unmodifiable(_items);

  int get length => _items.length;
  bool get isEmpty => _items.isEmpty;

  /// The song that plays next, or null.
  String? get next => _items.isEmpty ? null : _items.first;

  /// Puts [path] at the end. Returns its place in the list (1 is next), or 0 when it was reserved already (nothing changes).
  int reserve(String path, {String? by}) {
    if (_items.contains(path)) return 0;
    _items.add(path);
    if (by != null) _by[path] = by;
    notifyListeners();
    return _items.length;
  }

  /// Puts [path] first (it is moved there when it was reserved already).
  void reserveFirst(String path, {String? by}) {
    _items.remove(path);
    _items.insert(0, path);
    if (by != null) _by[path] = by;
    notifyListeners();
  }

  /// Takes the next song out of the list and gives it (null when there is none).
  String? takeNext() {
    if (_items.isEmpty) return null;
    final path = _items.removeAt(0);
    nowBy = _by.remove(path);
    nowPath = path;
    notifyListeners();
    return path;
  }

  /// Takes [path] out when it is reserved (a song played by hand that was waiting).
  void forget(String path) {
    if (_items.remove(path)) {
      nowBy = _by.remove(path);
      nowPath = path;
      notifyListeners();
    }
  }

  void removeAt(int index) {
    if (index < 0 || index >= _items.length) return;
    _by.remove(_items.removeAt(index));
    notifyListeners();
  }

  void moveUp(int index) {
    if (index <= 0 || index >= _items.length) return;
    final path = _items.removeAt(index);
    _items.insert(index - 1, path);
    notifyListeners();
  }

  void clear() {
    if (_items.isEmpty) return;
    _items.clear();
    _by.clear();
    notifyListeners();
  }
}
