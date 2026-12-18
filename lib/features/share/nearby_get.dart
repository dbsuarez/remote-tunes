/// The receiving side of a share nearby: the list of what the other phone shares, and the copy of what is ticked (the TV copy's
/// copier, which goes on from where a copy stopped and keeps each file's time from the other phone).
library;

import 'dart:convert';
import 'dart:io';

import '../tv/tv_copy.dart' show CopyProgress, TvCopier, remoteTunesRoot;
import 'share_files.dart';
import 'share_qr.dart';

/// What a phone shares: its name, and its files with their numbers on its server.
typedef ShareList = ({String name, List<ShareFile> files, Map<String, int> numbers});

/// The list of the phone of [qr] (null: it is not there, or it refused).
Future<ShareList?> fetchShareList(ShareQr qr, {Duration timeout = const Duration(seconds: 8)}) async {
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final r = await (await client.getUrl(Uri.parse('${qr.base}/list?k=${Uri.encodeQueryComponent(qr.key)}'))).close().timeout(timeout);
    if (r.statusCode != 200) {
      await r.drain<void>();
      return null;
    }
    final m = jsonDecode(await r.transform(utf8.decoder).join().timeout(timeout));
    if (m is! Map || m['files'] is! List) return null;
    final files = <ShareFile>[];
    final numbers = <String, int>{};
    for (final e in m['files'] as List) {
      if (e is List && e.length >= 4 && e[0] is int && e[1] is String && e[2] is int && e[3] is int) {
        files.add((rel: e[1] as String, size: e[2] as int, modified: e[3] as int));
        numbers[e[1] as String] = e[0] as int;
      }
    }
    return (name: '${m['name'] ?? ''}', files: files, numbers: numbers);
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

/// A copy going on: its end (how many came and how many did not) and how to stop it.
typedef NearbyCopy = ({Future<({int ok, int failed})> run, void Function() stop});

/// Copies [todo] of [list] from the phone of [qr] into [root].
NearbyCopy copyNearby(ShareQr qr, ShareList list, List<ShareFile> todo,
    {String root = remoteTunesRoot, required void Function(CopyProgress p) onProgress, void Function(String file, String why)? onProblem}) {
  final copier = TvCopier(
    root: root,
    base: qr.base,
    key: qr.key,
    files: [for (final f in todo) if (list.numbers[f.rel] != null) (i: list.numbers[f.rel]!, rel: f.rel, size: f.size)],
    modifiedOf: {for (final f in todo) f.rel: f.modified},
    onProgress: onProgress,
    onProblem: onProblem,
  );
  return (run: copier.run(), stop: copier.stop);
}
