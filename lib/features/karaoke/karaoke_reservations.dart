/// The reserved songs: what plays next, in the order it was asked for (the "RES" of the song keypad).
library;

import 'package:flutter/foundation.dart';

class KaraokeReservations extends ChangeNotifier {
  final List<String> _items = [];

  /// The reserved songs, the next one first.
  List<String> get items => List.unmodifiable(_items);

  int get length => _items.length;
  bool get isEmpty => _items.isEmpty;

  /// The song that plays next, or null.
  String? get next => _items.isEmpty ? null : _items.first;

  /// Puts [path] at the end. Returns its place in the list (1 is next), or 0 when it was reserved already (nothing changes).
  int reserve(String path) {
    if (_items.contains(path)) return 0;
    _items.add(path);
    notifyListeners();
    return _items.length;
  }

  /// Puts [path] first (it is moved there when it was reserved already).
  void reserveFirst(String path) {
    _items.remove(path);
    _items.insert(0, path);
    notifyListeners();
  }

  /// Takes the next song out of the list and gives it (null when there is none).
  String? takeNext() {
    if (_items.isEmpty) return null;
    final path = _items.removeAt(0);
    notifyListeners();
    return path;
  }

  /// Takes [path] out when it is reserved (a song played by hand that was waiting).
  void forget(String path) {
    if (_items.remove(path)) notifyListeners();
  }

  void removeAt(int index) {
    if (index < 0 || index >= _items.length) return;
    _items.removeAt(index);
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
    notifyListeners();
  }
}
