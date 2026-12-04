/// Standard MIDI files (`.mid`, and `.kar` which is the same with the words of the song inside): reads the lengths and
/// tempo, the words with when each is sung, and can give the same file shifted up or down by some semitones. Plain code,
/// no player in it.
library;

import 'dart:convert';
import 'dart:typed_data';

/// A file that cannot be read, with the reason in plain words.
class MidiFormatException implements Exception {
  const MidiFormatException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// One word (or syllable) of the song and the tick it is sung at.
class KaraokeWord {
  const KaraokeWord(this.tick, this.text);

  final int tick;
  final String text;
}

/// A line of the song: its words, in time order.
class KaraokeLine {
  const KaraokeLine(this.words);

  final List<KaraokeWord> words;

  int get tick => words.first.tick;
  String get text => words.map((w) => w.text).join();
}

class MidiFile {
  MidiFile._({
    required this.bytes,
    required this.ppq,
    required this.totalTicks,
    required this.tempos,
    required this.lines,
    required this.title,
    required this.artist,
    required Int32List noteBytes,
  }) : _noteBytes = noteBytes;

  /// The file as it was read.
  final Uint8List bytes;

  /// Ticks to a quarter note.
  final int ppq;
  final int totalTicks;

  /// Tempo changes: (tick, microseconds per quarter note), the first at tick 0.
  final List<(int, int)> tempos;

  /// The words of the song, a line at a time (empty: the file has none).
  final List<KaraokeLine> lines;

  /// What the file calls itself (from its `@T` lines or its first track name), or empty.
  final String title;
  final String artist;

  /// Where in [bytes] the note numbers of the notes that are not drums are, to shift them.
  final Int32List _noteBytes;

  bool get hasLyrics => lines.isNotEmpty;

  /// How many seconds into the song [tick] is, with the tempo changes of the file.
  double secondsAt(int tick) {
    var seconds = 0.0;
    for (var i = 0; i < tempos.length; i++) {
      final from = tempos[i].$1;
      if (from >= tick) break;
      final next = i + 1 < tempos.length ? tempos[i + 1].$1 : tick;
      final to = next < tick ? next : tick;
      seconds += (to - from) * tempos[i].$2 / ppq / 1e6;
    }
    return seconds;
  }

  double get totalSeconds => secondsAt(totalTicks);

  /// The tick that is [seconds] into the song (the inverse of [secondsAt]), kept within the song.
  int tickAt(double seconds) {
    if (seconds <= 0) return 0;
    var left = seconds;
    for (var i = 0; i < tempos.length; i++) {
      final from = tempos[i].$1;
      final to = i + 1 < tempos.length ? tempos[i + 1].$1 : totalTicks;
      final span = (to - from) * tempos[i].$2 / ppq / 1e6;
      if (left <= span || i == tempos.length - 1) return (from + left * 1e6 * ppq / tempos[i].$2).round().clamp(0, totalTicks);
      left -= span;
    }
    return totalTicks;
  }

  /// The same file with every note (but drums) moved by [semitones], kept within the range of MIDI.
  Uint8List transposed(int semitones) {
    if (semitones == 0) return bytes;
    final out = Uint8List.fromList(bytes);
    for (final at in _noteBytes) {
      out[at] = (out[at] + semitones).clamp(0, 127);
    }
    return out;
  }

  /// The largest file that is read (they are small; this keeps a wrong file from being read whole).
  static const mostBytes = 4 * 1024 * 1024;

  static MidiFile parse(Uint8List bytes, {String fallbackTitle = ''}) {
    if (bytes.length > mostBytes) throw const MidiFormatException('That file is too big to be a MIDI file.');
    if (bytes.length < 14 || String.fromCharCodes(bytes.sublist(0, 4)) != 'MThd') {
      throw const MidiFormatException('That is not a MIDI file.');
    }
    final data = ByteData.sublistView(bytes);
    final tracks = data.getUint16(10);
    final division = data.getUint16(12);
    if (division & 0x8000 != 0) throw const MidiFormatException('This kind of timing (SMPTE) is not supported.');
    final ppq = division == 0 ? 480 : division;
    var at = 8 + data.getUint32(4);

    final tempos = <(int, int)>[];
    final noteBytes = <int>[];
    var totalTicks = 0;
    // The words, per track and kind, to choose from after all are read.
    final lyricEvents = <(int, String)>[]; // meta 0x05
    final textByTrack = <int, List<(int, String)>>{}; // meta 0x01 that is not an @ line
    final infos = <String>[]; // the @T lines, in order
    var firstName = '';

    for (var t = 0; t < tracks && at + 8 <= bytes.length; t++) {
      if (String.fromCharCodes(bytes.sublist(at, at + 4)) != 'MTrk') break;
      final length = data.getUint32(at + 4);
      var i = at + 8;
      final end = (i + length) > bytes.length ? bytes.length : i + length;
      at = i + length;
      var tick = 0;
      var running = 0;

      int? variable() {
        var v = 0;
        for (var n = 0; n < 4; n++) {
          if (i >= end) return null;
          final c = bytes[i++];
          v = (v << 7) | (c & 0x7f);
          if (c & 0x80 == 0) return v;
        }
        return v;
      }

      while (i < end) {
        final delta = variable();
        if (delta == null || i >= end) break;
        tick += delta;
        var status = bytes[i];
        if (status == 0xFF) {
          if (i + 1 >= end) break;
          final type = bytes[i + 1];
          i += 2;
          final len = variable();
          if (len == null || i + len > end) break;
          final body = bytes.sublist(i, i + len);
          i += len;
          switch (type) {
            case 0x51 when len == 3:
              tempos.add((tick, (body[0] << 16) | (body[1] << 8) | body[2]));
            case 0x01:
              final text = _decode(body);
              if (text.startsWith('@')) {
                if (text.startsWith('@T') && infos.length < 4) infos.add(text.substring(2).trim());
              } else {
                (textByTrack[t] ??= []).add((tick, text));
              }
            case 0x05:
              lyricEvents.add((tick, _decode(body)));
            case 0x03:
              if (firstName.isEmpty && t <= 1) firstName = _decode(body).trim();
            case 0x2F:
              i = end;
          }
          continue;
        }
        if (status == 0xF0 || status == 0xF7) {
          i += 1;
          final len = variable();
          if (len == null) break;
          i += len;
          continue;
        }
        if (status & 0x80 != 0) {
          running = status;
          i += 1;
        } else {
          status = running;
          if (status == 0) break;
        }
        final kind = status & 0xF0;
        final size = (kind == 0xC0 || kind == 0xD0) ? 1 : 2;
        if (i + size > end) break;
        // Notes: on, off and the pressure of a key hold the note number first (drums are on channel 10 and are not moved).
        if ((kind == 0x80 || kind == 0x90 || kind == 0xA0) && (status & 0x0F) != 9) noteBytes.add(i);
        i += size;
      }
      if (tick > totalTicks) totalTicks = tick;
    }
    if (tracks == 0 || totalTicks == 0) throw const MidiFormatException('That MIDI file has no music in it.');

    tempos.sort((a, b) => a.$1.compareTo(b.$1));
    if (tempos.isEmpty || tempos.first.$1 != 0) tempos.insert(0, (0, 500000));

    // The words: Lyric events when there are some, otherwise the track with the most text.
    var source = lyricEvents;
    if (source.length < 8) {
      source = const [];
      for (final events in textByTrack.values) {
        if (events.length > source.length) source = events;
      }
      if (source.length < 8) source = lyricEvents.length > source.length ? lyricEvents : source;
    }
    final lines = _lines(source);
    var title = infos.isNotEmpty && infos.first.isNotEmpty ? infos.first : '';
    final artist = infos.length > 1 ? infos[1] : '';
    if (title.isEmpty) title = firstName.isNotEmpty && lines.isNotEmpty ? firstName : fallbackTitle;
    return MidiFile._(
      bytes: bytes,
      ppq: ppq,
      totalTicks: totalTicks,
      tempos: tempos,
      lines: lines,
      title: title.isEmpty ? fallbackTitle : title,
      artist: artist,
      noteBytes: Int32List.fromList(noteBytes),
    );
  }

  static String _decode(List<int> body) {
    try {
      return utf8.decode(body);
    } catch (_) {
      return latin1.decode(body);
    }
  }

  /// Turns the timed texts into lines. A `/` or `\` at the start, or a line break, starts a new line.
  static List<KaraokeLine> _lines(List<(int, String)> events) {
    final lines = <KaraokeLine>[];
    var current = <KaraokeWord>[];
    void end() {
      if (current.isNotEmpty) lines.add(KaraokeLine(current));
      current = [];
    }

    var breakNext = false;
    for (final (tick, raw) in events) {
      var text = raw;
      var before = breakNext;
      breakNext = false;
      if (text.startsWith('/') || text.startsWith(r'\') || text.startsWith('\r') || text.startsWith('\n')) {
        before = true;
        text = text.replaceFirst(RegExp(r'^[/\\\r\n]+'), '');
      }
      if (text.endsWith('\r') || text.endsWith('\n')) {
        breakNext = true;
        text = text.replaceFirst(RegExp(r'[\r\n]+$'), '');
      }
      text = text.replaceAll(RegExp(r'[\r\n]+'), ' ');
      if (before) end();
      if (text.isEmpty) continue;
      current.add(KaraokeWord(tick, text));
    }
    end();
    return lines;
  }
}
