/// The pages that take turns on the whole stage while nobody types: songs played lately, scores, singers, how to join. The same
/// page is drawn on the phone and on the TV (which gets it as [IdlePage.toJson]).
library;

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'party_panels.dart' show padNumber, partyPink;
import '../../core/widgets/tap_to_copy.dart';

/// What can take a turn, in this order.
enum IdleKind {
  recent('Recently played', 'RECENTLY PLAYED'),
  latest('Latest scores', 'LATEST SCORES'),
  singers('Singers tonight', 'SINGERS TONIGHT'),
  top('Top scores', 'TOP SCORES'),
  most('Most sung', 'MOST SUNG'),
  tryThese('Songs to try', 'TRY ONE OF THESE'),
  join('How to join (QR code)', 'SCAN TO JOIN');

  const IdleKind(this.label, this.heading);

  /// In the settings.
  final String label;
  final String heading;
}

/// A row: a song's number or a place ([n]), what it is, who it is by, and what stands at the end;
/// [shown]: the number as the keypads take it (the other machine's, with Reyna numbers on), null for six digits.
typedef IdleRow = ({int n, String? shown, String title, String sub, String end});

class IdlePage {
  const IdlePage({required this.heading, this.rows = const [], this.ranked = false, this.qr});

  final String heading;
  final List<IdleRow> rows;

  /// The numbers are places (1st, 2nd...), not song numbers.
  final bool ranked;

  /// The address guests scan.
  final String? qr;

  /// The most rows a page has.
  static const most = 8;

  Map<String, Object?> toJson() => {
        'heading': heading,
        if (ranked) 'ranked': true,
        if (qr != null) 'qr': qr,
        'rows': [for (final r in rows) {'n': r.n, if (r.shown != null) 's': r.shown, 't': r.title, 'a': r.sub, if (r.end.isNotEmpty) 'e': r.end}],
      };

  /// Null: there is no page in it (the stage asks to select a song).
  static IdlePage? fromJson(Map<String, Object?> j) {
    final rows = <IdleRow>[
      for (final r in j['rows'] as List? ?? const [])
        if (r is Map) (n: (r['n'] as num?)?.toInt() ?? 0, shown: r['s'] as String?, title: '${r['t'] ?? ''}', sub: '${r['a'] ?? ''}', end: '${r['e'] ?? ''}'),
    ];
    final qr = j['qr'] as String?;
    if (rows.isEmpty && qr == null) return null;
    return IdlePage(heading: '${j['heading'] ?? ''}', rows: rows, ranked: j['ranked'] == true, qr: qr);
  }
}

/// [page] over the whole of its space.
class IdlePageView extends StatelessWidget {
  const IdlePageView({super.key, required this.page, this.endGap = 0});

  final IdlePage page;

  /// Room kept free at the right side (a TV's own party has its code there): the rows stay clear of it.
  final double endGap;

  static const _amber = Color(0xFFFFC107);

  /// Gold, silver, bronze.
  static const _places = [Color(0xFFFFD54F), Color(0xFFCFD8DC), Color(0xFFFFAB73)];

  @override
  Widget build(BuildContext context) {
    return MediaQuery.withNoTextScaling(
      child: LayoutBuilder(
        builder: (context, box) {
          final h = box.maxHeight, w = max(box.maxWidth - endGap, box.maxWidth * 0.5);
          final gap = min(h * 0.05, w * 0.05);
          final head = min(h * 0.09, w * 0.065);
          final foot = head * 0.5;
          // The rows share what is left; a few rows do not become giants.
          final room = h - gap * 2 - head * 1.4 - foot * 1.6;
          final row = min(room / max(page.rows.length, 5), min(h * 0.125, w * 0.085));
          final size = row * 0.52;
          return Container(
            key: const Key('party-suggest'),
            color: const Color(0xB3101016),
            padding: EdgeInsets.fromLTRB(w * 0.05, gap, w * 0.05 + (box.maxWidth - w), gap),
            child: Column(
              children: [
                SizedBox(
                  height: head * 1.4,
                  child: FittedBox(fit: BoxFit.scaleDown, child: Text(page.heading, key: const Key('party-suggest-heading'), style: TextStyle(color: partyPink, fontSize: head, fontWeight: FontWeight.w900, letterSpacing: head * 0.12, height: 1.2, shadows: const [Shadow(blurRadius: 8)]))),
                ),
                Expanded(
                  child: page.qr != null
                      ? Center(
                          child: TapToCopy(
                            text: page.qr!,
                            child: Container(
                              color: Colors.white,
                              padding: EdgeInsets.all(gap * 0.4),
                              child: QrImageView(key: const Key('party-idle-qr'), data: page.qr!, size: max(40, min(room * 0.85, w * 0.6)), padding: EdgeInsets.zero),
                            ),
                          ),
                        )
                      : Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [for (var i = 0; i < page.rows.length; i++) _row(page.rows[i], i, row, size)],
                        ),
                ),
                SizedBox(
                  height: foot * 1.6,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(page.qr != null ? 'Scan with your phone to pick songs (same Wi-Fi)' : 'Type a song number to sing', style: TextStyle(color: Colors.white70, fontSize: foot, fontWeight: FontWeight.w600)),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _row(IdleRow r, int i, double height, double size) {
    final lead = page.ranked ? (i < 3 ? _places[i] : Colors.white70) : partyPink;
    return Container(
      key: r.n == 0 ? null : Key('party-suggest-${r.n}'),
      height: height,
      decoration: BoxDecoration(border: Border(top: i == 0 ? BorderSide.none : const BorderSide(color: Colors.white12))),
      child: Row(
        children: [
          SizedBox(
            width: size * (page.ranked ? 1.8 : 4.2),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(page.ranked ? '${r.n}' : (r.n == 0 ? '▶' : r.shown ?? padNumber(r.n)), style: TextStyle(color: lead, fontSize: size, fontWeight: FontWeight.w900, fontFeatures: const [FontFeature.tabularFigures()])),
            ),
          ),
          SizedBox(width: size * 0.5),
          Expanded(flex: 3, child: Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white, fontSize: size, fontWeight: FontWeight.w700, height: 1.2))),
          SizedBox(width: size * 0.6),
          Expanded(flex: 2, child: Text(r.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: _amber, fontSize: size * 0.85, fontWeight: FontWeight.w600, height: 1.2))),
          if (r.end.isNotEmpty) ...[
            SizedBox(width: size * 0.6),
            Text(r.end, style: TextStyle(color: lead, fontSize: size * 1.1, fontWeight: FontWeight.w900, height: 1.2)),
          ],
        ],
      ),
    );
  }
}
