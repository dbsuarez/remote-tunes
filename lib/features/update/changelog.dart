/// The list of what changed in each version, kept in the app (`assets/changelog.md`) so it can be read without GitHub.
/// A version has a heading, `## 1.0.69 — a short title`, and a list of lines that begin with `- `.
library;

import 'update_service.dart' show ReleaseNote;

/// Reads the changelog text into versions, newest first as written.
List<ReleaseNote> parseChangelog(String text) {
  final out = <ReleaseNote>[];
  String? version;
  var title = '';
  final lines = <String>[];
  void finish() {
    if (version != null) out.add(ReleaseNote(version: version!, title: title, notes: lines.join('\n').trim()));
    version = null;
    title = '';
    lines.clear();
  }

  for (final raw in text.split(RegExp(r'\r?\n'))) {
    final h = RegExp(r'^##\s+(\S+?)\s*(?:[—–-]+\s*(.*))?$').firstMatch(raw.trim());
    if (raw.startsWith('## ') && h != null) {
      finish();
      version = h.group(1);
      title = (h.group(2) ?? '').trim();
    } else if (version != null) {
      lines.add(raw.trimRight());
    }
  }
  finish();
  return out;
}

/// What GitHub wrote for a release, without the lines that are only links ("Full Changelog: https://...") or the heading it
/// puts first, so what is left is something to read (empty when there is nothing).
String cleanReleaseNotes(String body) {
  final keep = <String>[];
  for (final raw in body.split(RegExp(r'\r?\n'))) {
    final line = raw.trim();
    if (line.isEmpty) {
      if (keep.isNotEmpty && keep.last.isNotEmpty) keep.add('');
      continue;
    }
    if (RegExp(r"^#+\s*what'?s changed\s*$", caseSensitive: false).hasMatch(line)) continue;
    if (RegExp(r'^\**full changelog\**\s*:', caseSensitive: false).hasMatch(line)) continue;
    if (RegExp(r'^https?://\S+$').hasMatch(line)) continue;
    keep.add(line);
  }
  return keep.join('\n').trim();
}
