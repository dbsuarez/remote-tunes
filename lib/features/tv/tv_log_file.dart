/// Puts the logs of this phone and of the TV in one file of the RemoteTunes folder (see `tv_log.dart`).
library;

import 'dart:io';

import '../../core/file_access.dart';
import '../../core/format.dart';
import '../player/playback_log.dart';
import '../update/update_service.dart' show MethodChannelUpdateNative;
import 'tv_link.dart';
import 'tv_log.dart';
import '../to_try/to_try.dart';

const defaultLogFolder = '/storage/emulated/0/RemoteTunes/Logs';

/// The version of the app on this device ("1.0.97, build 120"), or "unknown".
Future<String> appVersionText() async {
  final me = await MethodChannelUpdateNative().info();
  return me == null ? 'unknown' : '${me.version}, build ${me.build}, ${me.abi}';
}

/// What a TV says of itself when its log is wanted.
Future<Map<String, Object?>> tvLogPayload(String name) async => {
      'name': name,
      'version': await appVersionText(),
      'system': '${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
      'lines': TvLog.instance.lines,
      'playback': PlaybackLog.lines,
      if (toTryMarks.value.isNotEmpty) 'toTry': toTryResults(await toTryList(), toTryMarks.value).split('\n'),
    };

class TvLogFile {
  const TvLogFile({this.folder = defaultLogFolder, this.version = appVersionText, this.access = const FileAccess()});

  /// The app's own (tests make theirs with another folder).
  static TvLogFile instance = const TvLogFile();

  final String folder;
  final Future<String> Function() version;
  final FileAccess access;

  /// How many files are kept, and how much of what a TV sends.
  static const _keep = 20;
  static const _mostLines = 1000;

  static List<String> _linesOf(Object? v) => [
        if (v is List)
          for (final l in v.take(_mostLines))
            if (l is String) l.length > 400 ? l.substring(0, 400) : l,
      ];

  static String _plain(Object? v) {
    final s = '${v ?? 'unknown'}'.replaceAll(RegExp(r'\s+'), ' ');
    return s.length > 160 ? s.substring(0, 160) : s;
  }

  /// The text of the file; [tv] is what the TV said (null: no TV answered). [onTv]: it is written on the TV itself ([name]
  /// is the TV's), from its party menu.
  Future<String> text(Map<String, Object?>? tv, DateTime at, {bool onTv = false, String name = ''}) async {
    List<String> block(String title, List<String> lines) => ['', '== $title ==', if (lines.isEmpty) 'nothing yet' else ...lines];
    final here = onTv ? 'This TV' : 'This phone';
    return [
      'RemoteTunes log, ${formatDayTime(at)}',
      '',
      '$here${onTv && name.isNotEmpty ? ' (${_plain(name)})' : ''}: ${await version()}, ${_plain('${Platform.operatingSystem} ${Platform.operatingSystemVersion}')}',
      if (!onTv) tv == null ? 'TV: none answered' : 'TV: ${_plain(tv['name'])}, ${_plain(tv['version'])}, ${_plain(tv['system'])}',
      ...block(onTv ? 'This TV' : 'This phone and the TV', TvLog.instance.lines),
      ...block('$here, playback', PlaybackLog.lines),
      if (tv != null) ...block('The TV', _linesOf(tv['lines'])),
      if (tv != null) ...block('The TV, playback', _linesOf(tv['playback'])),
      // The owner's To try marks made here, and the TV's.
      if (toTryMarks.value.isNotEmpty) ...block('$here, to try', toTryResults(await toTryList(), toTryMarks.value).split('\n').skip(1).toList()),
      if (tv != null && tv['toTry'] is List) ...block('The TV, to try', _linesOf(tv['toTry']).skip(1).toList()),
      '',
    ].join('\n');
  }

  /// Writes the file and gives its path. Throws a [FileSystemException] whose message can be shown.
  Future<String> save(Map<String, Object?>? tv, {DateTime? at, bool onTv = false, String name = ''}) async {
    final t = at ?? DateTime.now();
    if (!await access.canWriteAll()) throw const FileSystemException('Allow "All files access" for RemoteTunes first');
    final dir = Directory(folder);
    final String path;
    try {
      await dir.create(recursive: true);
      path = '$folder/log_${formatDay(t)}_${twoDigits(t.hour)}${twoDigits(t.minute)}${twoDigits(t.second)}.txt';
      await File(path).writeAsString(await text(tv, t, onTv: onTv, name: name), flush: true);
    } on FileSystemException {
      throw FileSystemException('The log could not be written on the ${onTv ? 'TV' : 'phone'}');
    }
    try {
      // The names sort by date. Only files this made are ever taken away.
      final old = [
        for (final e in dir.listSync())
          if (e is File && RegExp(r'^log_\d{4}-\d\d-\d\d_\d{6}\.txt$').hasMatch(e.uri.pathSegments.last)) e,
      ]..sort((a, b) => b.path.compareTo(a.path));
      for (final f in old.skip(_keep)) {
        f.deleteSync();
      }
    } on FileSystemException {
      // The old ones stay.
    }
    return path;
  }
}

/// A TV's Send log: both logs go in a file here. What to tell the person at the TV.
Future<({bool ok, String message})> keepTvLog(Map<String, Object?>? tv) async {
  try {
    final path = await TvLogFile.instance.save(tv);
    return (ok: true, message: 'Saved on the phone: RemoteTunes/Logs/${path.split('/').last}');
  } on FileSystemException catch (e) {
    return (ok: false, message: '${e.message}.');
  }
}

/// The TV party menu's button: the TV's own log goes in a file on the TV, for the owner to read later. What to tell the person.
Future<({bool ok, String message})> saveLogOnTv(String name) async {
  try {
    final path = await TvLogFile.instance.save(null, onTv: true, name: name);
    return (ok: true, message: 'Saved on this TV: RemoteTunes/Logs/${path.split('/').last}. Tell the owner what went wrong, and about when.');
  } on FileSystemException catch (e) {
    return (ok: false, message: '${e.message}.');
  }
}

/// The phone's own button: the log of the TV that is linked (if one is and it answers) and of this phone.
Future<({bool ok, String message})> saveLogs() async {
  Map<String, Object?>? tv;
  for (final link in TvLink.open.toList()) {
    tv = await link.askLog();
    if (tv != null) break;
  }
  final linked = TvLink.open.isNotEmpty;
  final said = await keepTvLog(tv);
  if (!said.ok || tv != null) return said;
  return (ok: true, message: '${said.message} (${linked ? 'the TV did not answer' : 'no TV is connected'}, so only this phone is in it)');
}
