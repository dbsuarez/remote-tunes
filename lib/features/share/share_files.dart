/// What a phone shares with a phone nearby: the files of RemoteTunes that the app plays (never logs, party photos, updates or
/// songbooks), and what the other phone has to fetch: what it lacks, or has of another size or time.
library;

import 'dart:io';

/// A shared file: its path from RemoteTunes (with `/`), its size and when it last changed (ms since 1970).
typedef ShareFile = ({String rel, int size, int modified});

/// The folders shared, in the order they are shown, and what they are called.
const shareKinds = <String, String>{
  'DATA': 'Songs',
  'MyPacks': 'Extra song packs',
  'MyKarMid': 'Your own songs',
  'SF': 'Sound fonts',
  'BGV': 'Background videos',
  'BGP': 'Background pictures',
  'Fonts': 'Fonts for the words',
  'Sounds': 'Party sounds',
  'Vocal Numbers': 'Spoken numbers',
  'Texts': 'Party texts',
  'MP3s': 'MP3s for the party',
};

/// The kinds not ticked at first (big, and not wanted on every device).
const shareUntickedKinds = {'BGV', 'MP3s'};

/// Every file under the shared folders of [root], by its path from [root]. Unfinished copies are left out.
Map<String, ShareFile> shareFilesUnder(String root) {
  final found = <String, ShareFile>{};
  for (final kind in shareKinds.keys) {
    final dir = Directory('$root/$kind');
    try {
      if (!dir.existsSync()) continue;
      for (final e in dir.listSync(recursive: true, followLinks: false)) {
        if (e is! File || e.path.endsWith('.part')) continue;
        final rel = e.path.substring(root.length + 1).replaceAll('\\', '/');
        try {
          final s = e.statSync();
          found[rel] = (rel: rel, size: s.size, modified: s.modified.millisecondsSinceEpoch);
        } catch (_) {}
      }
    } catch (_) {}
  }
  return found;
}

/// The same file: the same size, and times less than 2 s apart (some file systems keep whole seconds, or two).
bool sameFile(ShareFile a, ShareFile b) => a.size == b.size && (a.modified - b.modified).abs() < 2000;

bool _safe(String rel) => rel.isNotEmpty && !rel.startsWith('/') && !rel.split('/').contains('..') && !rel.contains('\\');

String _kindOf(String rel) => rel.split('/').first;

/// What of [theirs] to fetch: of the [kinds] ticked, missing here or not the same; a song pack's list (`.rtidx`) last, so a pack is
/// never read half new.
List<ShareFile> toFetch(Iterable<ShareFile> theirs, Map<String, ShareFile> mine, Set<String> kinds) {
  final out = [
    for (final f in theirs)
      if (_safe(f.rel) && kinds.contains(_kindOf(f.rel)) && !(mine[f.rel] != null && sameFile(mine[f.rel]!, f))) f,
  ];
  return [...out.where((f) => !f.rel.endsWith('.rtidx')), ...out.where((f) => f.rel.endsWith('.rtidx'))];
}

/// For each kind [theirs] has, what is missing here (0 files: up to date).
Map<String, ({int files, int bytes})> missingByKind(Iterable<ShareFile> theirs, Map<String, ShareFile> mine) {
  final out = <String, ({int files, int bytes})>{};
  for (final f in theirs) {
    final kind = _kindOf(f.rel);
    if (!shareKinds.containsKey(kind) || !_safe(f.rel)) continue;
    final was = out[kind] ?? (files: 0, bytes: 0);
    final have = mine[f.rel];
    out[kind] = have != null && sameFile(have, f) ? was : (files: was.files + 1, bytes: was.bytes + f.size);
  }
  return {for (final k in shareKinds.keys) if (out[k] != null) k: out[k]!};
}
