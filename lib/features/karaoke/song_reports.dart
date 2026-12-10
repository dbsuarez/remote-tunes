/// Songs that were reported (wrong words, out of time, bad sound): kept in a text file of the RemoteTunes folder, one line each, so
/// they can be fixed later. Nothing is held in memory.
library;

import 'dart:io';

const defaultReportsFolder = '/storage/emulated/0/RemoteTunes';

/// The reasons offered.
const reportReasons = ['Wrong words', 'Out of time', 'Bad sound', 'Wrong song', 'Other'];

class SongReport {
  const SongReport({required this.when, required this.number, required this.title, required this.artist, required this.reason, required this.by});

  final String when;
  final int number;
  final String title;
  final String artist;
  final String reason;
  final String by;
}

class SongReports {
  SongReports({this.folder = defaultReportsFolder});

  /// The app's own (tests make theirs with another folder).
  static SongReports instance = SongReports();

  final String folder;

  File get _file => File('$folder/song_reports.txt');

  String _clean(String s) => s.replaceAll(RegExp(r'[\t\r\n]+'), ' ').trim();

  Future<void> add({required String by, required int number, required String title, required String artist, required String reason, DateTime? at}) async {
    final t = at ?? DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final when = '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
    try {
      await Directory(folder).create(recursive: true);
      await _file.writeAsString('$when\t${number.toString().padLeft(6, '0')}\t${_clean(title)}\t${_clean(artist)}\t${_clean(reason)}\t${_clean(by)}\n', mode: FileMode.append, flush: true);
    } on FileSystemException {
      // A report that cannot be kept is lost, never a reason to stop the party.
    }
  }

  Future<List<SongReport>> read() async {
    try {
      if (!_file.existsSync()) return const [];
      final out = <SongReport>[];
      for (final line in await _file.readAsLines()) {
        final f = line.split('\t');
        if (f.length < 6) continue;
        out.add(SongReport(when: f[0], number: int.tryParse(f[1]) ?? 0, title: f[2], artist: f[3], reason: f[4], by: f[5]));
      }
      return out;
    } on FileSystemException {
      return const [];
    }
  }

  Future<void> clear() async {
    try {
      if (_file.existsSync()) await _file.delete();
    } on FileSystemException {
      // Left as it is.
    }
  }
}
