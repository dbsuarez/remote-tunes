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
    required this.lastNoteTick,
    required this.tempos,
    required this.lines,
    required this.title,
    required this.artist,
    required Int32List noteBytes,
    required Map<int, Int32List> loudBytes,
    required this.melody,
    required this.instruments,
    this.loudness = usualLoudness,
  })  : _noteBytes = noteBytes,
        _loudBytes = loudBytes;

  /// The file as it was read.
  final Uint8List bytes;

  /// Ticks to a quarter note.
  final int ppq;
  final int totalTicks;

  /// Where the last note ends (many files go on in silence after it), or 0 if the file has no notes.
  final int lastNoteTick;

  /// Tempo changes: (tick, microseconds per quarter note), the first at tick 0.
  final List<(int, int)> tempos;

  /// The words of the song, a line at a time (empty: the file has none).
  final List<KaraokeLine> lines;

  /// What the file calls itself (from its `@T` lines or its first track name), or empty.
  final String title;
  final String artist;

  /// Where in [bytes] the note numbers of the notes that are not drums are, to shift them.
  final Int32List _noteBytes;

  /// Where in [bytes] the loudness of each sounding note is, by channel (a 0 there silences the note: it becomes a note off).
  final Map<int, Int32List> _loudBytes;

  /// Which instruments play the tune that is sung (the guide melody), found from the words.
  final MelodyGuess melody;

  /// The instruments that play notes, by channel (not the drums), in channel order.
  final List<SongInstrument> instruments;

  /// How loud the file is written, 0 to 1: the average of its notes' strength, each with its channel's volume (CC7) and
  /// expression (CC11) at the time, as the synthesizer hears them (about squared). A song written loud is turned down ([evenGain]).
  final double loudness;

  /// The loudness of a usual song (the middle of 400 karaoke files: half of them within about 4 dB of it).
  static const usualLoudness = 0.32;

  /// The most a loud song is turned down (8 dB; the loudest of the 400 were 8.6 dB over the usual).
  static const leastGain = 0.4;

  /// What this song's sound is multiplied by to play at the usual loudness: only songs clearly louder than usual (by more than 2 dB,
  /// a quarter of the 400) are turned down; quiet ones are left alone (turned up, they could distort).
  double get evenGain {
    if (loudness <= usualLoudness * 1.26) return 1.0;
    return (usualLoudness / loudness).clamp(leastGain, 1.0);
  }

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

  /// The file as it is played: moved by [key] semitones, and the instruments on the channels in [melody] (the guide melody) at
  /// [level] % of their loudness (0: silent). Nothing else changes: the length, the timing and the words stay. With neither, the
  /// file itself.
  Uint8List render({int key = 0, Set<int> melody = const {}, int level = 100}) {
    final shifted = transposed(key);
    if (level >= 100) return shifted;
    final notes = [for (final c in melody) ?_loudBytes[c]];
    if (notes.isEmpty) return shifted;
    final out = identical(shifted, bytes) ? Uint8List.fromList(bytes) : shifted;
    final share = level.clamp(0, 100) / 100;
    for (final at in notes.expand((l) => l)) {
      // Softer by [level] (a note still sounds: 0 is "note off"); at 0 it is silent.
      if (out[at] != 0) out[at] = share == 0 ? 0 : (out[at] * share).round().clamp(1, 127);
    }
    return out;
  }

  /// The same file with a new title and artist: the `@T` lines of the first track (the first is the title, the second the artist; a
  /// third, the kind of file, stays as it is). Nothing else changes: the music and the words are copied as they are. A line is
  /// left out when its text is empty; with no `@T` lines the new ones go after the `@` lines at the start of the file.
  Uint8List withTags({required String title, required String artist}) {
    final data = ByteData.sublistView(bytes);
    // The tracks (where each chunk starts, where its events start and end) and their events.
    final chunks = <({int at, int start, int end, List<({int delta, Uint8List body, bool isAt, bool isTitleLine})> events})>[];
    var at = 8 + data.getUint32(4);
    final count = data.getUint16(10);
    while (chunks.length < count && at + 8 <= bytes.length && String.fromCharCodes(bytes.sublist(at, at + 4)) == 'MTrk') {
      final start = at + 8;
      final wanted = start + data.getUint32(at + 4);
      final end = wanted > bytes.length ? bytes.length : wanted;
      chunks.add((at: at, start: start, end: end, events: _scan(start, end)));
      at = wanted;
    }
    if (chunks.isEmpty) throw const MidiFormatException('That MIDI file has no track to put the name in.');
    // The track that has the `@T` lines now; with none, the first.
    final target = chunks.firstWhere((c) => c.events.any((e) => e.isTitleLine), orElse: () => chunks.first);
    final events = target.events;
    final end = target.end;

    Uint8List line(String text) {
      final one = text.replaceAll(RegExp(r'\s+'), ' ').trim();
      final words = utf8.encode('@T$one');
      return Uint8List.fromList([0xFF, 0x01, ..._variable(words.length), ...words]);
    }

    final fresh = [if (title.trim().isNotEmpty || artist.trim().isNotEmpty) line(title), if (artist.trim().isNotEmpty) line(artist)];
    final firstT = events.indexWhere((e) => e.isTitleLine);
    var insertAt = firstT;
    if (insertAt < 0) {
      insertAt = 0;
      while (insertAt < events.length && events[insertAt].isAt) {
        insertAt++;
      }
    }

    final out = BytesBuilder();
    var carry = 0;
    var replaced = 0;
    void put(int delta, List<int> body) {
      out.add(_variable(delta));
      out.add(body);
    }

    void insertNew() {
      for (final body in fresh) {
        put(0, body);
      }
    }

    if (insertAt == 0 && firstT < 0) insertNew();
    for (var n = 0; n < events.length; n++) {
      final e = events[n];
      if (e.isTitleLine && replaced < 2) {
        // The first two lines are the ones that are replaced (their time goes on to the next event).
        if (replaced == 0 && fresh.isNotEmpty) {
          put(e.delta, fresh.first);
          for (final body in fresh.skip(1)) {
            put(0, body);
          }
        } else {
          carry += e.delta;
        }
        replaced++;
        continue;
      }
      put(e.delta + carry, e.body);
      carry = 0;
      if (firstT < 0 && n + 1 == insertAt) insertNew();
    }
    final track = out.toBytes();
    final head = BytesBuilder()
      ..add(bytes.sublist(0, target.at))
      ..add([0x4D, 0x54, 0x72, 0x6B])
      ..add([track.length >> 24 & 0xFF, track.length >> 16 & 0xFF, track.length >> 8 & 0xFF, track.length & 0xFF])
      ..add(track)
      ..add(bytes.sublist(end));
    return head.toBytes();
  }

  /// The events of the track whose bytes are [start] to [end]: when each comes after the one before, its bytes as they are, and
  /// whether it is a `@` text line and whether a `@T` one.
  List<({int delta, Uint8List body, bool isAt, bool isTitleLine})> _scan(int start, int end) {
    final events = <({int delta, Uint8List body, bool isAt, bool isTitleLine})>[];
    var i = start;
    var running = 0;
    int variable() {
      var v = 0;
      for (var n = 0; n < 4 && i < end; n++) {
        final c = bytes[i++];
        v = (v << 7) | (c & 0x7f);
        if (c & 0x80 == 0) break;
      }
      return v;
    }

    const damaged = MidiFormatException('That MIDI file is damaged, so its name was not changed.');
    while (i < end) {
      final delta = variable();
      if (i >= end) break;
      final from = i;
      var isAt = false;
      var isT = false;
      final status = bytes[i];
      if (status == 0xFF) {
        final type = i + 1 < end ? bytes[i + 1] : 0;
        i += 2;
        final len = variable();
        if (i + len > end) throw damaged;
        if (type == 0x01 && len > 0 && bytes[i] == 0x40) {
          isAt = true;
          isT = len >= 2 && bytes[i + 1] == 0x54;
        }
        i += len;
      } else if (status == 0xF0 || status == 0xF7) {
        i += 1;
        i += variable();
      } else {
        var kind = status;
        if (status & 0x80 != 0) {
          running = status;
          i += 1;
        } else {
          kind = running;
          if (kind == 0) throw damaged;
        }
        i += ((kind & 0xF0) == 0xC0 || (kind & 0xF0) == 0xD0) ? 1 : 2;
      }
      if (i > end) throw damaged;
      events.add((delta: delta, body: Uint8List.sublistView(bytes, from, i), isAt: isAt, isTitleLine: isT));
    }
    return events;
  }

  static List<int> _variable(int value) {
    final out = [value & 0x7F];
    var v = value >> 7;
    while (v > 0) {
      out.insert(0, (v & 0x7F) | 0x80);
      v >>= 7;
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
    // The sounding notes of each channel: when they start and where their loudness is; and what each channel is.
    final noteOns = <int, List<int>>{};
    final loudBytes = <int, List<int>>{};
    final programs = <int, int>{};
    final trackNames = <int, String>{};
    // For the loudness: (tick, channel, what, value), what being 7 (volume), 11 (expression) or 0 (a note's strength).
    final loudEvents = <(int, int, int, int)>[];
    var totalTicks = 0;
    var lastNoteTick = 0;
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
      var trackName = '';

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
              trackName = _decode(body).trim();
              if (firstName.isEmpty && t <= 1) firstName = trackName;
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
        if ((kind == 0x80 || kind == 0x90) && tick > lastNoteTick) lastNoteTick = tick;
        final channel = status & 0x0F;
        if ((kind == 0x80 || kind == 0x90 || kind == 0xA0) && channel != 9) noteBytes.add(i);
        if (kind == 0x90 && channel != 9 && bytes[i + 1] > 0) {
          (noteOns[channel] ??= []).add(tick);
          (loudBytes[channel] ??= []).add(i + 1);
          if (trackName.isNotEmpty) trackNames.putIfAbsent(channel, () => trackName);
        }
        if (kind == 0xC0) programs.putIfAbsent(channel, () => bytes[i]);
        if (kind == 0x90 && bytes[i + 1] > 0) loudEvents.add((tick, channel, 0, bytes[i + 1]));
        if (kind == 0xB0 && (bytes[i] == 7 || bytes[i] == 11)) loudEvents.add((tick, channel, bytes[i], bytes[i + 1]));
        i += size;
      }
      if (tick > totalTicks) totalTicks = tick;
    }
    if (tracks == 0 || totalTicks == 0) throw const MidiFormatException('That MIDI file has no music in it.');

    tempos.sort((a, b) => a.$1.compareTo(b.$1));
    if (tempos.isEmpty || tempos.first.$1 != 0) tempos.insert(0, (0, 500000));

    // The words: Lyric events when there are some, otherwise the track with the most text.
    // Some files also keep the words as phonetic spelling for a singing synthesizer ("DHUX mUWd IHz rAYt"): those are not shown
    // when the file has its words as ordinary text too.
    var source = lyricEvents;
    final phonetic = _looksPhonetic(lyricEvents);
    if (source.length < 8 || phonetic) {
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
      lastNoteTick: lastNoteTick,
      tempos: tempos,
      lines: lines,
      title: title.isEmpty ? fallbackTitle : title,
      artist: artist,
      noteBytes: Int32List.fromList(noteBytes),
      loudBytes: {for (final e in loudBytes.entries) e.key: Int32List.fromList(e.value)},
      melody: MelodyGuess.find(ppq: ppq, words: [for (final l in lines) for (final w in l.words) w.tick], notes: noteOns),
      instruments: [
        for (final c in noteOns.keys.toList()..sort())
          SongInstrument(channel: c, name: trackNames[c] ?? '', kind: programs[c] == null ? null : instrumentKind(programs[c]!)),
      ],
      loudness: _loudnessOf(loudEvents),
    );
  }

  /// Whether the texts are phoneme spellings: many pieces with letters in an irregular case (`mUWd`, `rAYt`, `spER`), which
  /// real words hardly ever have (a word is all lower case, all capitals, or one capital then lower case).
  static bool _looksPhonetic(List<(int, String)> events) {
    var words = 0;
    var odd = 0;
    for (final (_, text) in events) {
      final t = text.replaceAll(RegExp('[^A-Za-z]'), '');
      if (t.length < 2) continue;
      words++;
      final lower = t == t.toLowerCase();
      final upper = t == t.toUpperCase();
      final capitalized = t.substring(0, 1) == t.substring(0, 1).toUpperCase() && t.substring(1) == t.substring(1).toLowerCase();
      if (!lower && !upper && !capitalized) odd++;
    }
    return words >= 8 && odd / words >= 0.25;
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

/// An instrument of a song: its channel (0 to 15), the name of its track (or empty) and what kind it is (from its General MIDI
/// sound; null when the file does not say).
/// See [MidiFile.loudness]. The events of all tracks are taken in time order (a channel's volume is often set in another track).
double _loudnessOf(List<(int, int, int, int)> events) {
  if (events.isEmpty) return MidiFile.usualLoudness;
  // Stable: at the same tick, a control set before a note (in its track) still comes first.
  final ordered = [for (var i = 0; i < events.length; i++) (events[i], i)]..sort((a, b) {
      final t = a.$1.$1.compareTo(b.$1.$1);
      return t != 0 ? t : a.$2.compareTo(b.$2);
    });
  final volume = List<int>.filled(16, 100), expression = List<int>.filled(16, 127);
  var sum = 0.0, notes = 0;
  for (final ((_, channel, what, value), _) in ordered) {
    switch (what) {
      case 7:
        volume[channel] = value;
      case 11:
        expression[channel] = value;
      default:
        final a = value / 127 * volume[channel] / 127 * expression[channel] / 127;
        sum += a * a;
        notes++;
    }
  }
  return notes == 0 ? MidiFile.usualLoudness : sum / notes;
}

class SongInstrument {
  const SongInstrument({required this.channel, required this.name, this.kind});
  final int channel;
  final String name;
  final String? kind;

  /// "Channel 4 · Flute · Melody", for a list to choose from.
  String get label => ['Channel ${channel + 1}', ?kind, if (name.isNotEmpty) name].join(' · ');
}

/// The kind of a General MIDI sound (0 to 127), in a word.
String instrumentKind(int program) => const [
      'Piano', 'Bells', 'Organ', 'Guitar', 'Bass', 'Strings', 'Ensemble', 'Brass', //
      'Sax', 'Flute', 'Synth lead', 'Synth pad', 'Synth effect', 'World', 'Percussion', 'Sound effect',
    ][(program.clamp(0, 127)) ~/ 8];

/// Which instruments play the guide melody (the tune that is sung), and whether that is sure.
///
/// The melody is the instrument that starts a note on (almost) every sung word and plays few notes that are not on a word. A
/// song often has it on two instruments at once; both are the melody. Found on the real songs: sure for about 9 in 10.
class MelodyGuess {
  const MelodyGuess(this.channels, {this.sure = false});
  static const none = MelodyGuess({});

  final Set<int> channels;
  final bool sure;

  /// [words]: when each word is sung; [notes]: when each note starts, by channel (the drums left out).
  static MelodyGuess find({required int ppq, required List<int> words, required Map<int, List<int>> notes}) {
    final sung = words.toSet().toList()..sort();
    if (sung.length < 8) return none;
    final near = ppq ~/ 8 < 1 ? 1 : ppq ~/ 8;
    bool close(List<int> sorted, int at) {
      var lo = 0, hi = sorted.length;
      while (lo < hi) {
        final mid = (lo + hi) >> 1;
        if (sorted[mid] < at - near) {
          lo = mid + 1;
        } else {
          hi = mid;
        }
      }
      return lo < sorted.length && sorted[lo] <= at + near;
    }

    final scores = <(int, double, double)>[]; // channel, the share of words it plays on, the share of its notes on a word
    for (final e in notes.entries) {
      if (e.key == 9 || e.value.isEmpty) continue;
      final starts = [...e.value]..sort();
      final onWords = sung.where((w) => close(starts, w)).length / sung.length;
      final onNotes = starts.where((t) => close(sung, t)).length / starts.length;
      scores.add((e.key, onWords, onNotes));
    }
    // Sure: on most words, and most of its notes are on words. Also sure: on nearly every word, with a few notes between.
    final good = [for (final s in scores) if ((s.$2 >= 0.6 && s.$3 >= 0.75) || (s.$2 >= 0.85 && s.$3 >= 0.5)) s];
    if (good.isNotEmpty) {
      final top = good.map((s) => s.$2).reduce((a, b) => a > b ? a : b);
      return MelodyGuess({for (final s in good) if (s.$2 >= top - 0.15) s.$1}, sure: true);
    }
    // Not sure: the best one, when it is on words often enough to be worth turning off.
    (int, double, double)? best;
    for (final s in scores) {
      if (best == null || s.$2 * s.$3 > best.$2 * best.$3) best = s;
    }
    if (best != null && best.$2 >= 0.4 && best.$3 >= 0.4) return MelodyGuess({best.$1});
    return none;
  }
}
