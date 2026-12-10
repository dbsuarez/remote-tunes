/// The list shown on the select screen while nobody types: songs played lately, or some at random. It wears the same clothes
/// as the rest of the stage: the dark card with the pink border of the score, the pink number, the white title, the amber artist.
library;

import 'package:flutter/material.dart';

import 'party_panels.dart' show padNumber, partyPink;
import 'party_server.dart';

class PartySuggestions extends StatelessWidget {
  const PartySuggestions({super.key, required this.songs, required this.heading, required this.size});

  final List<PartySong> songs;

  /// RECENTLY PLAYED, or TRY ONE OF THESE.
  final String heading;

  /// The font size of a row.
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('party-suggest'),
      constraints: const BoxConstraints(maxWidth: 900),
      margin: const EdgeInsets.only(top: 14),
      padding: EdgeInsets.symmetric(horizontal: size * 1.2, vertical: size * 0.7),
      decoration: BoxDecoration(color: const Color(0xDD14141A), borderRadius: BorderRadius.circular(24), border: Border.all(color: partyPink, width: 2)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(heading, key: const Key('party-suggest-heading'), textAlign: TextAlign.center, style: TextStyle(color: partyPink, fontSize: size * 1.1, fontWeight: FontWeight.w900, letterSpacing: 3)),
          SizedBox(height: size * 0.5),
          for (final s in songs)
            Padding(
              key: Key('party-suggest-${s.number}'),
              padding: EdgeInsets.symmetric(vertical: size * 0.22),
              child: Row(
                children: [
                  // The columns line up: number, title, artist.
                  SizedBox(width: size * 4.4, child: Text(padNumber(s.number), style: TextStyle(color: partyPink, fontSize: size, fontWeight: FontWeight.w800, fontFeatures: const [FontFeature.tabularFigures()]))),
                  Expanded(flex: 3, child: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Colors.white, fontSize: size, fontWeight: FontWeight.w700))),
                  SizedBox(width: size),
                  Expanded(flex: 2, child: Text(s.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: const Color(0xFFFFC107), fontSize: size * 0.9, fontWeight: FontWeight.w600))),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
