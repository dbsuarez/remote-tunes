/// A memory of what the phone and the TV said to each other, so a problem on the TV can be understood afterwards: the song titles
/// that were sent, the lists asked for, what went wrong. Kept in memory only; it leaves the device when the owner presses Send log.
/// Never in it: the codes, tokens and keys that let a device in, or the addresses of songs on the internet (some hold a key).
library;

import '../../core/format.dart';
import 'tv_protocol.dart';

class TvLog {
  TvLog({DateTime Function()? now}) : _now = now ?? DateTime.now;

  /// The one of this device (a phone or a TV).
  static TvLog instance = TvLog();

  static const keep = 400;
  static const _longest = 300;
  static const _longestProblem = 1500;

  final DateTime Function() _now;
  final _lines = <String>[];

  /// Which of [_lines] stay when the log is full: connecting and problems, so a busy hour does not push out how it began.
  final _sticky = <bool>[];
  static const keepSticky = 120;

  /// What was last said of the messages that come several times a second, to keep only the changes.
  final _last = <String, String>{};

  List<String> get lines => List.unmodifiable(_lines);

  String? _same;
  int _times = 1;

  /// [what] as it is written down: what follows the ? of an address (it can hold a key) is left out, on one line.
  static String plain(String what) => what.replaceAllMapped(RegExp(r'(https?://[^\s?]+)\?\S*'), (m) => '${m[1]}?…').replaceAll(RegExp(r'\s+'), ' ');

  /// On a TV with a phone connected: a problem is told to the phone too, so the phone's log has it even if the TV is gone
  /// before Send log.
  static void Function(String text)? onProblem;

  void add(String what, {bool sticky = false}) {
    final text = plain(what);
    sticky = sticky || text.startsWith('problem,');
    // The same thing over and over (an error in each frame) is one line, so it does not push out the rest.
    if (text == _same && _lines.isNotEmpty) {
      _lines[_lines.length - 1] = '${_lines.last.replaceFirst(RegExp(r' \(×\d+\)$'), '')} (×${++_times})';
      return;
    }
    _same = text;
    _times = 1;
    final t = _now();
    final line = '${twoDigits(t.hour)}:${twoDigits(t.minute)}:${twoDigits(t.second)}.${t.millisecond.toString().padLeft(3, '0')}  $text';
    // A problem is kept whole enough to say why (a video decoder's reason comes at the end of a long message).
    final most = text.startsWith('problem,') ? _longestProblem : _longest;
    _lines.add(line.length > most ? '${line.substring(0, most)}…' : line);
    _sticky.add(sticky);
    if (_lines.length > keep) {
      // The oldest line that may go; when the kept ones are too many, the oldest of them.
      final many = _sticky.where((s) => s).length > keepSticky;
      final i = many ? 0 : _sticky.indexOf(false);
      _lines.removeAt(i < 0 ? 0 : i);
      _sticky.removeAt(i < 0 ? 0 : i);
    }
  }

  /// A message that was sent ([out]) or heard.
  void message(Map<String, Object?> m, {required bool out}) {
    final kind = m['t'];
    // Twice a second while songs are copied: the start and the end of it are written down instead.
    if (kind == TvFrom.copying) return;
    // Whole log files: their names are enough.
    if (kind == TvFrom.logs) {
      final files = m['files'];
      add('${out ? 'sent ' : 'heard'} logs: ${files is List ? files.length : 0} files');
      return;
    }
    final side = out ? 'sent ' : 'heard';
    final repeats = kind == TvFrom.state || kind == TvTo.castState;
    final text = repeats ? '$kind playing=${m['playing']}${m['done'] == true ? ' done' : ''}' : describe(m);
    if (repeats) {
      if (_last['$side$kind'] == text) return;
      _last['$side$kind'] = text;
    } else if (kind == TvTo.cast || kind == TvTo.load) {
      _last.clear();
    }
    add('$side $text');
  }

  void clear() {
    _lines.clear();
    _sticky.clear();
    _last.clear();
    _same = null;
  }

  /// Fields that are never written down, and the ones whose size is enough.
  static const _secret = {'token', 'pin', 'key', 'port'};
  static const _bulky = {'bytes'};

  /// [m] in one line. Only known plain fields; anything else is named, not shown.
  static String describe(Map<String, Object?> m) {
    final kind = m['t'];
    final out = StringBuffer('$kind');
    m.forEach((k, v) {
      // In `info` the key is the song's, in semitones.
      if (k == 't' || (_secret.contains(k) && !(kind == TvTo.info && k == 'key'))) return;
      out.write(' $k=${_value(k, v)}');
    });
    return out.toString();
  }

  static String _value(String k, Object? v) {
    if (_bulky.contains(k) && v is String) return '(${v.length} characters)';
    if (v is String) {
      final uri = v.startsWith('http') ? Uri.tryParse(v) : null;
      if (uri != null) return '(address at ${uri.host})';
      // A text (what went wrong on the TV, what is said) is kept longer: its end is often the reason.
      final most = k == 'text' ? 1200 : 80;
      return '"${v.length > most ? '${v.substring(0, most)}…' : v}"';
    }
    if (v is List) {
      // The first few are enough to see what kind of text is in them.
      return '${v.length}[${v.take(3).map((e) => _value('', e)).join(', ')}${v.length > 3 ? ', …' : ''}]';
    }
    if (v is Map) {
      return '{${v.entries.where((e) => !_secret.contains(e.key)).map((e) => '${e.key}: ${_value('${e.key}', e.value)}').join(', ')}}';
    }
    return '$v';
  }
}

/// Something went wrong that the app goes on without: it is kept for Send log ([where]: what was being done).
void logProblem(String where, Object error) {
  final text = 'problem, $where: $error';
  TvLog.instance.add(text);
  try {
    TvLog.onProblem?.call(TvLog.plain(text));
  } catch (_) {}
}
