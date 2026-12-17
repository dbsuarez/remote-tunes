/// The owner's "To try" list: what has not been tried on a real phone or TV yet (assets/to_try.md), with a mark for each one
/// (Works, Doesn't work with a note, Skip) kept on this device. Hidden until switched on.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show AssetBundle, rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

@immutable
class TryItem {
  const TryItem({required this.id, required this.version, required this.group, required this.doThis, required this.see});

  final String id;
  final String version;

  /// The group's key (tv, phone, guests).
  final String group;
  final String doThis;
  final String see;
}

@immutable
class TryGroup {
  const TryGroup(this.key, this.title, this.items);

  final String key;
  final String title;
  final List<TryItem> items;
}

/// Reads the list: `## key — Title` starts a group, `### id · version` an item, then `Do:` and `See:` (a line after either
/// goes on with it). Anything before the first group is the file's own notes.
List<TryGroup> parseToTry(String text) {
  final groups = <TryGroup>[];
  String? key, title;
  var items = <TryItem>[];
  String? id, version, doThis, see;
  var into = '';

  void endItem() {
    if (id != null && key != null) {
      items.add(TryItem(id: id!, version: version ?? '', group: key, doThis: (doThis ?? '').trim(), see: (see ?? '').trim()));
    }
    id = version = doThis = see = null;
    into = '';
  }

  void endGroup() {
    endItem();
    if (key case final k?) groups.add(TryGroup(k, title ?? k, items));
    items = [];
  }

  for (final raw in const LineSplitter().convert(text)) {
    final line = raw.trimRight();
    if (line.startsWith('### ')) {
      endItem();
      final head = line.substring(4).split('·');
      id = head.first.trim();
      version = head.length > 1 ? head[1].trim() : '';
    } else if (line.startsWith('## ')) {
      endGroup();
      final head = line.substring(3).split('—');
      key = head.first.trim();
      title = head.length > 1 ? head.sublist(1).join('—').trim() : key;
    } else if (id != null && line.startsWith('Do:')) {
      doThis = line.substring(3).trim();
      into = 'do';
    } else if (id != null && line.startsWith('See:')) {
      see = line.substring(4).trim();
      into = 'see';
    } else if (id != null && line.trim().isNotEmpty) {
      if (into == 'do') doThis = '$doThis ${line.trim()}';
      if (into == 'see') see = '$see ${line.trim()}';
    }
  }
  endGroup();
  return groups;
}

enum TryMark { works, broken, skip }

@immutable
class TryNote {
  const TryNote(this.mark, [this.note = '']);

  final TryMark mark;
  final String note;

  Map<String, Object> toJson() => {'m': mark.name, if (note.isNotEmpty) 'n': note};

  static TryNote? fromJson(Object? j) {
    if (j is! Map) return null;
    final m = TryMark.values.where((v) => v.name == j['m']).firstOrNull;
    return m == null ? null : TryNote(m, (j['n'] as String?) ?? '');
  }
}

/// Whether the owner switched the list on (Settings on a phone; the TV's party menu).
final toTryShown = ValueNotifier<bool>(false);

/// The marks made on this device, by item id.
final toTryMarks = ValueNotifier<Map<String, TryNote>>(const {});

const _shownKey = 'to_try_shown';
const _marksKey = 'to_try_marks';

Future<void> loadToTry() async {
  final p = await SharedPreferences.getInstance();
  toTryShown.value = p.getBool(_shownKey) ?? false;
  try {
    final j = jsonDecode(p.getString(_marksKey) ?? '{}');
    toTryMarks.value = {
      if (j is Map)
        for (final e in j.entries)
          if (TryNote.fromJson(e.value) case final n?) '${e.key}': n,
    };
  } catch (_) {
    toTryMarks.value = const {};
  }
}

Future<void> setToTryShown(bool on) async {
  toTryShown.value = on;
  await (await SharedPreferences.getInstance()).setBool(_shownKey, on);
}

/// Marks [id]; null takes the mark away.
Future<void> markToTry(String id, TryNote? note) async {
  final next = Map<String, TryNote>.of(toTryMarks.value);
  if (note == null) {
    next.remove(id);
  } else {
    next[id] = note;
  }
  toTryMarks.value = next;
  await (await SharedPreferences.getInstance()).setString(_marksKey, jsonEncode({for (final e in next.entries) e.key: e.value.toJson()}));
}

/// The list in the app (null until read once).
List<TryGroup>? _list;

Future<List<TryGroup>> toTryList({AssetBundle? bundle}) async =>
    _list ??= parseToTry(await (bundle ?? rootBundle).loadString('assets/to_try.md'));

/// For tests.
@visibleForTesting
void resetToTryList() => _list = null;

/// How many are not marked yet (Doesn't work counts as still to try).
int toTryLeft(List<TryGroup> groups, Map<String, TryNote> marks) => groups
    .expand((g) => g.items)
    .where((i) => marks[i.id] == null || marks[i.id]!.mark == TryMark.broken)
    .length;

/// The marks as plain text, to paste into a chat or keep in a log: one line each, the notes with them.
String toTryResults(List<TryGroup> groups, Map<String, TryNote> marks, {String? device}) {
  final lines = <String>['To try results${device == null ? '' : ' ($device)'}:'];
  for (final g in groups) {
    final marked = [for (final i in g.items) if (marks[i.id] case final n?) (i, n)];
    if (marked.isEmpty) continue;
    lines.add('');
    lines.add('${g.title}:');
    for (final (i, n) in marked) {
      final word = switch (n.mark) { TryMark.works => 'works', TryMark.broken => "DOESN'T WORK", TryMark.skip => 'skipped' };
      lines.add('- ${i.id} (${i.version}): $word${n.note.isEmpty ? '' : ' — ${n.note}'}');
    }
  }
  if (lines.length == 1) lines.add('nothing marked yet');
  return lines.join('\n');
}
