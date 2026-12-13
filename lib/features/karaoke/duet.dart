/// Duets: a reserved song sung by two. The lines are shared out between them (a verse each, or a line each), and the lines the
/// song sings more than once (the chorus) are for both. Each line shows whose it is, in that singer's colour.
library;

import 'package:flutter/material.dart';

import 'lyric_stage.dart';

/// Who sings a line of a duet.
enum DuetPart { one, two, both }

/// How the two singers take turns.
enum DuetTurns {
  verse('By verse', 'One sings a verse, the other the next. The chorus is for both.'),
  line('By line', 'One line each. The chorus is for both.');

  const DuetTurns(this.label, this.help);
  final String label;
  final String help;
}

/// The colours of the two singers, and of the lines for both.
const duetColours = {DuetPart.one: Color(0xFF29B6F6), DuetPart.two: Color(0xFFFF2D95), DuetPart.both: Color(0xFFFFC107)};

/// The two singers of a duet, as shown: "Ana & Ben".
String duetName(String one, String two) => '$one & $two';

/// A pause this long between two lines ends a verse.
const duetVerseGapMs = 3500;

/// Who sings each of [lines] ([lines] in time order).
List<DuetPart> duetParts(List<StageLine> lines, DuetTurns turns) {
  String plain(String s) => s.toLowerCase().replaceAll(RegExp(r"[^\p{L}\p{N}]+", unicode: true), ' ').trim();
  final count = <String, int>{};
  for (final l in lines) {
    final t = plain(l.text);
    if (t.isNotEmpty) count[t] = (count[t] ?? 0) + 1;
  }
  bool chorus(int i) {
    final t = plain(lines[i].text);
    // A short cry ("oh", "yeah") said again is no chorus.
    return t.length >= 8 && (count[t] ?? 0) >= 2;
  }

  final parts = <DuetPart>[];
  var turn = DuetPart.two; // the first turn goes to the first singer
  var endOfLast = -1;
  var lastWasBoth = true;
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    if (chorus(i)) {
      parts.add(DuetPart.both);
      lastWasBoth = true;
    } else {
      final newTurn = turns == DuetTurns.line || lastWasBoth || (endOfLast >= 0 && l.startMs - endOfLast >= duetVerseGapMs);
      if (newTurn) turn = turn == DuetPart.one ? DuetPart.two : DuetPart.one;
      parts.add(turn);
      lastWasBoth = false;
    }
    final w = l.words;
    endOfLast = w.length > 1 ? w.last.ms : l.startMs + 2000;
  }
  // By verse with no pauses at all, the first singer would sing it all: then they take two lines each.
  if (turns == DuetTurns.verse && !parts.contains(DuetPart.two) && parts.where((p) => p == DuetPart.one).length > 2) {
    var n = 0;
    for (var i = 0; i < parts.length; i++) {
      if (parts[i] == DuetPart.both) continue;
      parts[i] = (n++ ~/ 2).isEven ? DuetPart.one : DuetPart.two;
    }
  }
  return parts;
}

/// [lines] with each one marked for [one], [two] or both.
List<StageLine> duetLines(List<StageLine> lines, {required String one, required String two, DuetTurns turns = DuetTurns.verse}) {
  final parts = duetParts(lines, turns);
  return [
    for (var i = 0; i < lines.length; i++)
      StageLine(lines[i].words, part: parts[i], singer: switch (parts[i]) { DuetPart.one => one, DuetPart.two => two, DuetPart.both => 'Both' }),
  ];
}

/// What a duet is, to be sent to a TV (null: no duet).
Map<String, Object?> duetJson({required String one, required String two, required DuetTurns turns}) => {'one': one, 'two': two, 'turns': turns.name};

/// [lines] marked as the duet [json] says (as they are when it is not a duet).
List<StageLine> duetLinesFrom(List<StageLine> lines, Object? json) {
  if (json is! Map) return lines;
  final one = json['one'], two = json['two'];
  if (one is! String || two is! String || one.isEmpty || two.isEmpty) return lines;
  final turns = DuetTurns.values.where((t) => t.name == json['turns']).firstOrNull ?? DuetTurns.verse;
  return duetLines(lines, one: one, two: two, turns: turns);
}

/// The singer's name in their colour, before a line of a duet.
class DuetTag extends StatelessWidget {
  const DuetTag({super.key, required this.part, required this.singer, required this.fontSize});
  final DuetPart part;
  final String singer;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final colour = duetColours[part]!;
    return Container(
      key: Key('duet-tag-${part.name}'),
      padding: EdgeInsets.symmetric(horizontal: fontSize * 0.4, vertical: fontSize * 0.1),
      decoration: BoxDecoration(color: colour, borderRadius: BorderRadius.circular(fontSize)),
      child: Text(singer, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.black, fontWeight: FontWeight.w800, fontSize: fontSize)),
    );
  }
}

/// Asks who sings a song with the one who reserved it: a name typed or one of [known]. Returns the name, an empty text to sing it
/// alone again, or null when nothing changes.
Future<String?> askDuetPartner(BuildContext context, {String? current, List<String> known = const []}) {
  final typed = TextEditingController(text: current ?? '');
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Sing it as a duet'),
      content: SizedBox(
        width: 360,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Who sings it with them? The lines are shared out, and the chorus is for both.'),
          const SizedBox(height: 12),
          TextField(
            key: const Key('duet-name'),
            controller: typed,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Name'),
            onSubmitted: (v) => Navigator.pop(c, v.trim()),
          ),
          if (known.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final n in known.take(12)) ActionChip(key: Key('duet-known-$n'), label: Text(n), onPressed: () => Navigator.pop(c, n)),
            ]),
          ],
        ]),
      ),
      actions: [
        if (current != null) TextButton(key: const Key('duet-alone'), onPressed: () => Navigator.pop(c, ''), child: const Text('Sing it alone')),
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        FilledButton(key: const Key('duet-ok'), onPressed: () => Navigator.pop(c, typed.text.trim()), child: const Text('Duet')),
      ],
    ),
  );
}
