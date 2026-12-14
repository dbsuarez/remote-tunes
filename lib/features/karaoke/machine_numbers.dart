/// Another karaoke machine's numbers for our songs (for example a Platinum songbook's), so guests can type the numbers they know.
///
/// The file `machine-numbers.csv` sits beside the song pack. Its first line names the machine (`name,Reyna`); every other line is
/// `theirNumber,ourNumber`. A song of ours can have more than one of their numbers; one of their numbers stands for one song.
library;

import 'dart:io';

const machineNumbersName = 'machine-numbers.csv';

class MachineNumbers {
  MachineNumbers(this.name, Map<int, int> ours) : _ours = Map.unmodifiable(ours) {
    for (final e in ours.entries) {
      (_theirs[e.value] ??= <int>[]).add(e.key);
    }
    for (final l in _theirs.values) {
      l.sort();
    }
  }

  /// What the machine is called on the screens ("Reyna").
  final String name;

  /// Their number to ours.
  final Map<int, int> _ours;

  /// Our number to theirs (smallest first).
  final Map<int, List<int>> _theirs = {};

  /// The numbers in use (the library screen reads them with the song pack); null: there are none.
  static MachineNumbers? current;

  int get length => _ours.length;

  /// Our song for their number [theirs] (null: they have no such song here).
  int? ourOf(int theirs) => _ours[theirs];

  /// Their numbers for our song [ours] (empty: none).
  List<int> theirsOf(int ours) => _theirs[ours] ?? const [];

  /// Our songs whose number of theirs starts with [digits]: the exact one first, then the rest by their number (a search typed
  /// as a number, while the keypads take theirs).
  List<int> oursStartingWith(String digits) {
    final wanted = digits.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    final hits = [for (final e in _ours.entries) if (e.key.toString().startsWith(wanted)) e]
      ..sort((a, b) => a.key.compareTo(b.key));
    final seen = <int>{};
    return [for (final e in hits) if (seen.add(e.value)) e.value];
  }

  /// "Reyna 28419" for our song [ours] (null: it has no number of theirs).
  String? labelOf(int ours) {
    final t = theirsOf(ours);
    return t.isEmpty ? null : '$name ${t.join(', ')}';
  }

  /// Reads the text of a numbers file; null when it is not one.
  static MachineNumbers? parse(String text) {
    final lines = text.split(RegExp(r'\r?\n'));
    if (lines.isEmpty) return null;
    final head = lines.first.replaceFirst('﻿', '').split(',');
    if (head.length < 2 || head.first.trim().toLowerCase() != 'name' || head[1].trim().isEmpty) return null;
    final ours = <int, int>{};
    for (final line in lines.skip(1)) {
      final cells = line.split(',');
      if (cells.length < 2) continue;
      final theirs = int.tryParse(cells[0].trim());
      final our = int.tryParse(cells[1].trim());
      if (theirs == null || our == null || theirs <= 0 || our <= 0) continue;
      ours.putIfAbsent(theirs, () => our);
    }
    return ours.isEmpty ? null : MachineNumbers(head[1].trim(), ours);
  }

  /// The numbers file at [path]; null when there is none or it cannot be read.
  static Future<MachineNumbers?> load(String path) async {
    try {
      final f = File(path);
      if (!f.existsSync()) return null;
      return parse(await f.readAsString());
    } catch (_) {
      return null;
    }
  }
}

/// The song number a keypad means: what was typed, or with [machine] on, our song for their number (-1: none).
int ourNumberFor(int typed, {required bool machine}) {
  final m = MachineNumbers.current;
  if (!machine || m == null) return typed;
  return m.ourOf(typed) ?? -1;
}

/// What is shown for a song that has no number of theirs while the keypads take theirs: nothing to type (it is found by its title).
const noMachineNumber = '—';

/// How a song's number is shown: six digits, or with [machine] on, their number ([noMachineNumber] when it has none).
String shownNumber(int ours, {required bool machine}) {
  if (ours == 0) return 'YouTube';
  final m = MachineNumbers.current;
  if (machine && m != null) {
    final t = m.theirsOf(ours);
    return t.isEmpty ? noMachineNumber : '${t.first}';
  }
  return ours.toString().padLeft(6, '0');
}
