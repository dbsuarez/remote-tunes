/// The logs a TV saved from its party menu ("Something went wrong? Save a log") come to the phone when it links to that TV: they
/// are kept in `RemoteTunes/Logs/TV <name>`, and can be read in the app.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/file_access.dart';
import 'cast_ports.dart' show CastLink;
import 'tv_log_file.dart' show defaultLogFolder;
import 'tv_protocol.dart';

/// The folder on this phone for the logs of the TV called [tv].
String tvLogsFolder(String tv, {String root = defaultLogFolder}) {
  final safe = tv.replaceAll(RegExp(r'[\\/:*?"<>|]+'), ' ').trim();
  return '$root/TV ${safe.isEmpty ? 'unnamed' : safe}';
}

bool _isLogName(String name) => RegExp(r'^log_\d{4}-\d\d-\d\d_\d{6}\.txt$').hasMatch(name);

/// Asks the TV of [link] for the logs it saved that this phone has not got, and keeps them. Says how many came (with a Read
/// button that opens [read]). How many were kept (0: none, or the TV did not answer: an older TV does not).
Future<int> collectTvLogs(
  CastLink link, {
  required ScaffoldMessengerState? messenger,
  required void Function(String folder) read,
  String root = defaultLogFolder,
  FileAccess access = const FileAccess(),
  Duration wait = const Duration(seconds: 10),
}) async {
  if (!await access.canWriteAll()) return 0;
  final folder = Directory(tvLogsFolder(link.tv, root: root));
  final have = [
    if (folder.existsSync())
      for (final e in folder.listSync())
        if (e is File && _isLogName(e.uri.pathSegments.last)) e.uri.pathSegments.last,
  ];
  final reply = link.messages.firstWhere((m) => m['t'] == TvFrom.logs).timeout(wait);
  link.send(TvTo.logsAsk, {'have': have});
  final Map<String, Object?> m;
  try {
    m = await reply;
  } catch (_) {
    return 0;
  }
  final files = m['files'];
  var kept = 0;
  if (files is List) {
    for (final f in files) {
      if (f is! List || f.length != 2 || f[0] is! String || f[1] is! String) continue;
      final name = f[0] as String;
      if (!_isLogName(name)) continue;
      try {
        await folder.create(recursive: true);
        await File('${folder.path}/$name').writeAsString(f[1] as String, flush: true);
        kept++;
      } on FileSystemException {
        break;
      }
    }
  }
  if (kept > 0) {
    messenger?.showSnackBar(SnackBar(
      duration: const Duration(seconds: 12),
      content: Text('${link.tv} saved ${kept == 1 ? 'a log' : '$kept logs'} (something went wrong there). Kept on this phone.'),
      action: SnackBarAction(label: 'Read', onPressed: () => read(folder.path)),
    ));
  }
  return kept;
}

/// The logs kept in [folder], the newest first; a tap shows one.
class TvLogsScreen extends StatelessWidget {
  const TvLogsScreen({super.key, required this.folder, required this.tv});

  final String folder;
  final String tv;

  List<File> _files() {
    final dir = Directory(folder);
    if (!dir.existsSync()) return const [];
    return [
      for (final e in dir.listSync())
        if (e is File && _isLogName(e.uri.pathSegments.last)) e,
    ]..sort((a, b) => b.path.compareTo(a.path));
  }

  /// "13 Dec 2026, 21:04:05" from log_2026-12-13_210405.txt.
  static String when(String name) {
    final m = RegExp(r'^log_(\d{4})-(\d\d)-(\d\d)_(\d\d)(\d\d)(\d\d)\.txt$').firstMatch(name);
    if (m == null) return name;
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final month = int.parse(m[2]!);
    return '${int.parse(m[3]!)} ${months[(month - 1).clamp(0, 11)]} ${m[1]}, ${m[4]}:${m[5]}:${m[6]}';
  }

  @override
  Widget build(BuildContext context) {
    final files = _files();
    return Scaffold(
      appBar: AppBar(title: Text('Logs from $tv')),
      body: files.isEmpty
          ? const Center(child: Text('No logs from this TV.'))
          : ListView(children: [
              for (final f in files)
                ListTile(
                  key: Key('tvlogs-${f.uri.pathSegments.last}'),
                  leading: const Icon(Icons.description_outlined),
                  title: Text(when(f.uri.pathSegments.last)),
                  subtitle: Text(f.uri.pathSegments.last),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _LogText(file: f))),
                ),
            ]),
    );
  }
}

class _LogText extends StatelessWidget {
  const _LogText({required this.file});
  final File file;

  @override
  Widget build(BuildContext context) {
    String text;
    try {
      text = file.readAsStringSync();
    } catch (_) {
      text = 'This log could not be read.';
    }
    return Scaffold(
      appBar: AppBar(title: Text(TvLogsScreen.when(file.uri.pathSegments.last))),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: SelectableText(text, key: const Key('tvlogs-text'), style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
      ),
    );
  }
}
