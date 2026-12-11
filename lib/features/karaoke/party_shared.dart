/// The lists guests share at a party: with all the guests (seen while the party lasts), or given to the host, who takes them
/// as a playlist or not.
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'party_saved.dart';

class SharedList {
  const SharedList({required this.id, required this.owner, required this.by, required this.name, required this.songs});

  final String id;

  /// The token of the guest (a secret of theirs: never sent to others).
  final String owner;
  final String by;
  final String name;

  /// Each with a title and an artist, and a number or a video.
  final List<Map<String, Object?>> songs;

  Map<String, Object?> toJson() => {'id': id, 'owner': owner, 'by': by, 'name': name, 'songs': songs};

  static SharedList? fromJson(Object? j) => j is Map && j['id'] is String && j['owner'] is String && j['by'] is String && j['name'] is String
      ? SharedList(id: j['id'] as String, owner: j['owner'] as String, by: j['by'] as String, name: j['name'] as String, songs: PartySaved.clean(j['songs']))
      : null;

  String get count => '${songs.length} song${songs.length == 1 ? '' : 's'}';
}

class PartyShared extends ChangeNotifier {
  PartyShared({this.onDisk = true});

  final bool onDisk;

  // Not under karaoke_ or party_: those go in the backup.
  static const _prefsKey = 'guests_lists';

  /// How many lists of each kind one guest can have.
  static const perGuest = 3;

  final List<SharedList> _lists = [], _gifts = [];
  Future<void>? _loading;
  bool _gone = false;

  /// Shared with all the guests.
  List<SharedList> get lists => List.unmodifiable(_lists);

  /// Given to the host, and not yet answered.
  List<SharedList> get gifts => List.unmodifiable(_gifts);

  SharedList? byId(String id) => _lists.where((l) => l.id == id).firstOrNull;

  Future<void> load() => _loading ??= () async {
        if (!onDisk) return;
        try {
          final text = (await SharedPreferences.getInstance()).getString(_prefsKey);
          if (text == null) return;
          final m = jsonDecode(text) as Map;
          List<SharedList> of(String key) => [for (final l in m[key] as List) if (SharedList.fromJson(l) case final s?) s];
          _lists.insertAll(0, of('lists'));
          _gifts.insertAll(0, of('gifts'));
          if (!_gone) notifyListeners();
        } catch (_) {/* what cannot be read is left out */}
      }();

  Future<void> _changed() async {
    if (_gone) return;
    notifyListeners();
    if (!onDisk) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_lists.isEmpty && _gifts.isEmpty) {
        await prefs.remove(_prefsKey);
      } else {
        await prefs.setString(_prefsKey, jsonEncode({'lists': [for (final l in _lists) l.toJson()], 'gifts': [for (final l in _gifts) l.toJson()]}));
      }
    } catch (_) {/* they last until the app closes */}
  }

  /// Shares a list, or with [toHost] gives it to the host. One of that guest under the same name is replaced. Gives what is wrong, if
  /// anything is.
  Future<String?> add(SharedList list, {bool toHost = false}) async {
    await load();
    final all = toHost ? _gifts : _lists;
    bool mine(SharedList l) => l.owner == list.owner;
    bool same(SharedList l) => mine(l) && l.name.toLowerCase() == list.name.toLowerCase();
    if (!all.any(same) && all.where(mine).length >= perGuest) {
      return toHost ? 'The host has $perGuest lists of yours to look at first.' : 'You share $perGuest lists already. Stop sharing one first.';
    }
    all.removeWhere(same);
    all.add(list);
    await _changed();
    return null;
  }

  /// Stops sharing a list ([owner]: only if it is that guest's).
  Future<bool> remove(String id, {String? owner}) async {
    final before = _lists.length;
    _lists.removeWhere((l) => l.id == id && (owner == null || l.owner == owner));
    if (_lists.length == before) return false;
    await _changed();
    return true;
  }

  /// The host has answered.
  Future<void> removeGift(String id) async {
    _gifts.removeWhere((l) => l.id == id);
    await _changed();
  }

  /// The party is over: nothing is shared any more. What was given to the host stays until it is answered.
  Future<void> endParty() async {
    if (_lists.isEmpty) return;
    _lists.clear();
    await _changed();
  }

  @override
  void dispose() {
    _gone = true;
    super.dispose();
  }
}

/// The lists guests gave, for the host to take or not. Takes no room when there are none.
class GuestGifts extends StatelessWidget {
  const GuestGifts({super.key, required this.shared, required this.onTake});

  final PartyShared shared;

  /// Makes a playlist of the list, and gives what to say about it.
  final Future<String> Function(SharedList list) onTake;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: shared,
        builder: (context, _) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final l in shared.gifts)
              Card(
                key: ValueKey('gift-${l.id}'),
                child: ListTile(
                  leading: const Icon(Icons.card_giftcard_rounded),
                  title: Text(l.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text('From ${l.by} • ${l.count}', maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(key: ValueKey('gift-no-${l.id}'), tooltip: 'No, thanks', icon: const Icon(Icons.close_rounded), onPressed: () => shared.removeGift(l.id)),
                      FilledButton(
                        key: ValueKey('gift-yes-${l.id}'),
                        onPressed: () async {
                          final messenger = ScaffoldMessenger.maybeOf(context);
                          final text = await onTake(l);
                          messenger?.showSnackBar(SnackBar(content: Text(text)));
                        },
                        child: const Text('Accept'),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      );
}
