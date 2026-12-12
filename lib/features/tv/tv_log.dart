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

  final DateTime Function() _now;
  final _lines = <String>[];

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

  void add(String what) {
    final text = plain(what);
    // The same thing over and over (an error in each frame) is one line, so it does not push out the rest.
    if (text == _same && _lines.isNotEmpty) {
      _lines[_lines.length - 1] = '${_lines.last.replaceFirst(RegExp(r' \(×\d+\)$'), '')} (×${++_times})';
      return;
    }
    _same = text;
    _times = 1;
    final t = _now();
    final line = '${twoDigits(t.hour)}:${twoDigits(t.minute)}:${twoDigits(t.second)}.${t.millisecond.toString().padLeft(3, '0')}  $text';
    _lines.add(line.length > _longest ? '${line.substring(0, _longest)}…' : line);
    if (_lines.length > keep) _lines.removeAt(0);
  }

  /// A message that was sent ([out]) or heard.
  void message(Map<String, Object?> m, {required bool out}) {
    final kind = m['t'];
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
      final most = k == 'text' ? 240 : 80;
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
