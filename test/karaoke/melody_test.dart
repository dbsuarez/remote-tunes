import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_player.dart';
import 'package:remote_tunes/features/karaoke/karaoke_session.dart';
import 'package:remote_tunes/features/karaoke/melody_memory.dart';
import 'package:remote_tunes/features/karaoke/midi_file.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'karaoke_session_test.dart' show FakeKaraokeEngine;

List<int> _vlq(int v) {
  final out = [v & 0x7f];
  v >>= 7;
  while (v > 0) {
    out.insert(0, (v & 0x7f) | 0x80);
    v >>= 7;
  }
  return out;
}

List<int> _track(List<int> body) =>
    [...'MTrk'.codeUnits, (body.length >> 24) & 255, (body.length >> 16) & 255, (body.length >> 8) & 255, body.length & 255, ...body];

/// One track of events (tick, bytes), in tick order, ended.
List<int> _events(List<(int, List<int>)> events) {
  events.sort((a, b) => a.$1.compareTo(b.$1));
  final body = <int>[];
  var last = 0;
  for (final (tick, bytes) in events) {
    body
      ..addAll(_vlq(tick - last))
      ..addAll(bytes);
    last = tick;
  }
  return _track([...body, 0, 0xFF, 0x2F, 0]);
}

/// A song with words every [step] ticks: [melody] channels play a note on each word (and nothing else), channel 0 plays a chord
/// on every 4th beat only, the drums (channel 10) play on every word. [extra] channels play notes between the words only.
Uint8List song({
  int words = 32,
  int step = 240,
  Set<int> melody = const {3},
  Set<int> extra = const {},
  String melodyName = 'Melody',
}) {
  final lyric = <(int, List<int>)>[
    for (var w = 0; w < words; w++) (w * step, [0xFF, 0x05, 3, ...'la '.codeUnits]),
  ];
  final tracks = <List<int>>[
    _events([(0, [0xFF, 0x51, 3, 0x07, 0xA1, 0x20])]),
    _events(lyric),
  ];
  for (final ch in melody) {
    tracks.add(_events([
      (0, [0xFF, 0x03, melodyName.length, ...melodyName.codeUnits]),
      (0, [0xC0 | ch, 73]), // a flute
      for (var w = 0; w < words; w++) ...[
        (w * step, [0x90 | ch, 60 + w % 5, 90]),
        (w * step + step - 10, [0x80 | ch, 60 + w % 5, 0]),
      ],
    ]));
  }
  tracks.add(_events([
    (0, [0xC0, 0]), // a piano
    for (var b = 0; b < words * step; b += 960) ...[
      (b + 120, [0x90, 48, 70]),
      (b + 120, [0x90, 52, 70]),
      (b + 120, [0x90, 55, 70]),
      (b + 900, [0x80, 48, 0]),
      (b + 900, [0x80, 52, 0]),
      (b + 900, [0x80, 55, 0]),
    ],
    for (var w = 0; w < words; w++) ...[
      (w * step, [0x99, 36, 100]),
      (w * step + 20, [0x89, 36, 0]),
    ],
  ]));
  for (final ch in extra) {
    tracks.add(_events([
      for (var w = 0; w < words; w++) ...[
        (w * step + step ~/ 2, [0x90 | ch, 40, 80]),
        (w * step + step ~/ 2 + 50, [0x80 | ch, 40, 0]),
      ],
    ]));
  }
  return Uint8List.fromList([
    ...'MThd'.codeUnits, 0, 0, 0, 6, 0, 1, 0, tracks.length, 480 >> 8, 480 & 255,
    for (final t in tracks) ...t,
  ]);
}

/// The note-ons that sound (velocity above 0) on each channel.
Map<int, int> soundingNotes(Uint8List bytes) {
  final out = <int, int>{};
  _noteOns(bytes, (ch, v) {
    if (v > 0) out.update(ch, (n) => n + 1, ifAbsent: () => 1);
  });
  return out;
}

/// The strongest note-on (velocity) on each channel that sounds.
Map<int, int> loudest(Uint8List bytes) {
  final out = <int, int>{};
  _noteOns(bytes, (ch, v) {
    if (v > (out[ch] ?? 0)) out[ch] = v;
  });
  return out;
}

void _noteOns(Uint8List bytes, void Function(int channel, int velocity) each) {
  var at = 14;
  while (at + 8 <= bytes.length) {
    final len = (bytes[at + 4] << 24) | (bytes[at + 5] << 16) | (bytes[at + 6] << 8) | bytes[at + 7];
    var i = at + 8;
    final end = i + len;
    var running = 0;
    while (i < end) {
      while (bytes[i] & 0x80 != 0) {
        i++;
      }
      i++;
      final s = bytes[i];
      if (s == 0xFF) {
        final l = bytes[i + 2];
        i += 3 + l;
        continue;
      }
      if (s & 0x80 != 0) {
        running = s;
        i++;
      }
      final kind = running & 0xF0;
      if (kind == 0x90) each(running & 0x0F, bytes[i + 1]);
      i += (kind == 0xC0 || kind == 0xD0) ? 1 : 2;
    }
    at = end;
  }
}

void main() {
  test('the melody is the instrument that plays a note on the words and little else: found, and sure', () {
    final f = MidiFile.parse(song());
    expect(f.melody.channels, {3});
    expect(f.melody.sure, isTrue);
  });

  test('a melody played by two instruments at once is both of them', () {
    final f = MidiFile.parse(song(melody: {1, 4}));
    expect(f.melody.channels, {1, 4});
  });

  test('the drums are never the melody, nor an instrument that plays between the words', () {
    final f = MidiFile.parse(song(extra: {6}));
    expect(f.melody.channels, {3});
    expect(f.melody.channels.contains(9), isFalse);
  });

  test('a song with no instrument on the words has no melody (nothing to turn off)', () {
    final f = MidiFile.parse(song(melody: const {}));
    expect(f.melody.channels, isEmpty);
    expect(f.melody.sure, isFalse);
  });

  test('a song with only a few words (or none) has no melody', () {
    final f = MidiFile.parse(song(words: 4));
    expect(f.melody.channels, isEmpty);
  });

  test('the instruments of the song are listed with their track name and kind, the drums left out', () {
    final f = MidiFile.parse(song(extra: {6}));
    final byChannel = {for (final i in f.instruments) i.channel: i};
    expect(byChannel.keys.toSet(), {0, 3, 6});
    expect(byChannel[3]!.name, 'Melody');
    expect(byChannel[3]!.kind, 'Flute');
    expect(byChannel[0]!.kind, 'Piano');
    expect(byChannel[6]!.kind, isNull, reason: 'no program change: unknown');
  });

  test('render without the melody: its notes are silent, everything else plays, the length and timing stay', () {
    final f = MidiFile.parse(song(melody: {1, 4}));
    final before = soundingNotes(f.bytes);
    final quiet = f.render(melody: {1, 4}, level: 0);
    final after = soundingNotes(quiet);
    expect(quiet.length, f.bytes.length);
    expect(before[1], 32);
    expect(after[1], isNull);
    expect(after[4], isNull);
    expect(after[0], before[0]);
    expect(after[9], before[9], reason: 'the drums play on');
    final again = MidiFile.parse(quiet);
    expect(again.lines.map((l) => l.text).toList(), f.lines.map((l) => l.text).toList());
    expect(again.totalTicks, f.totalTicks);
  });

  test('render with a key and no melody does both; with neither it is the file itself', () {
    final f = MidiFile.parse(song());
    expect(f.render(), same(f.bytes));
    final both = f.render(key: 2, melody: {3}, level: 0);
    expect(soundingNotes(both)[3], isNull);
    expect(MidiFile.parse(both).render(key: -2).length, f.bytes.length);
    expect(both.contains(50), isTrue, reason: 'the chord 48 moved up 2');
  });

  test('the melody at a part of its loudness: its notes are softer, the others stay; at full it is the file itself', () {
    final f = MidiFile.parse(song());
    expect(loudest(f.bytes)[3], 90);
    expect(loudest(f.render(melody: {3}, level: 50))[3], 45);
    expect(loudest(f.render(melody: {3}, level: 25))[3], 23);
    expect(loudest(f.render(melody: {3}, level: 75))[3], 68);
    expect(loudest(f.render(melody: {3}, level: 25))[0], 70, reason: 'the piano stays as loud');
    expect(soundingNotes(f.render(melody: {3}, level: 1))[3], 32, reason: 'a soft note still sounds');
    expect(f.render(melody: {3}), same(f.bytes));
  });

  test('the melody button goes 0, 25, 50, 75, 100 and round again', () {
    expect([for (final l in [0, 25, 50, 75, 100, 30]) nextMelodyLevel(l)], [25, 50, 75, 100, 0, 50]);
  });

  final dir = Directory('docs/ambiance/for-app/karaoke');
  test('the real karaoke songs: the melody is found in most, and turning it off keeps every file readable', () {
    final files = [for (final f in dir.listSync().whereType<File>()) if (RegExp(r'\.(mid|kar)$', caseSensitive: false).hasMatch(f.path)) f];
    var found = 0, sure = 0, withWords = 0;
    for (final file in files) {
      final MidiFile m;
      try {
        m = MidiFile.parse(file.readAsBytesSync());
      } on MidiFormatException {
        continue;
      }
      if (!m.hasLyrics) continue;
      withWords++;
      if (m.melody.channels.isNotEmpty) found++;
      if (m.melody.sure) sure++;
      final quiet = m.render(melody: m.melody.channels, level: 0);
      expect(quiet.length, m.bytes.length);
      expect(MidiFile.parse(quiet).totalTicks, m.totalTicks, reason: file.path);
    }
    expect(found / withWords, greaterThan(0.9));
    expect(sure / withWords, greaterThan(0.85));
  }, skip: dir.existsSync() ? false : 'the sample songs are not on this computer');

  group('the session', () {
    late FakeKaraokeEngine engine;
    KaraokeSession open({int melody = 100}) =>
        KaraokeSession(engine: engine, file: MidiFile.parse(song(melody: {1, 4})), melody: melody, pollEvery: const Duration(hours: 1));
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      engine = FakeKaraokeEngine();
    });

    test('a song starts with the melody as asked: off silences the melody instruments from the first note', () async {
      final s = open(melody: 0);
      expect(s.hasMelody, isTrue);
      await s.start(SoundfontChoice.bundled);
      expect(s.melodyLevel, 0);
      expect(soundingNotes(engine.loaded!)[1], isNull);
      expect(soundingNotes(engine.loaded!)[4], isNull);
      expect(soundingNotes(engine.loaded!)[0], isNotNull);
      final on = open();
      await on.start(SoundfontChoice.bundled);
      expect(engine.loaded, same(on.file.bytes), reason: 'on, at the usual key: the file itself');
    });

    test('turning the melody off while singing loads the song again and goes on from the same place', () async {
      final s = open();
      await s.start(SoundfontChoice.bundled);
      engine.tick = 900;
      await s.refresh();
      engine.calls.clear();
      await s.setMelodyLevel(0);
      expect(s.melodyLevel, 0);
      expect(engine.calls, ['load', 'tempo 1.00', 'seek 900', 'play']);
      expect(soundingNotes(engine.loaded!)[1], isNull);
      await s.setKey(2);
      expect(soundingNotes(engine.loaded!)[1], isNull, reason: 'a key change keeps the melody off');
      await s.setMelodyLevel(50);
      expect(loudest(engine.loaded!)[1], 45);
      expect(loudest(engine.loaded!)[4], 45);
      await s.setMelodyLevel(100);
      expect(loudest(engine.loaded!)[1], 90);
    });

    test('the melody instruments can be chosen by hand (for a song where the guess is wrong)', () async {
      final s = open(melody: 0);
      await s.start(SoundfontChoice.bundled);
      await s.setMelodyChannels({0});
      expect(s.melodyChannels, {0});
      expect(soundingNotes(engine.loaded!)[0], isNull);
      expect(soundingNotes(engine.loaded!)[1], 32);
    });

    test('a song with no melody found: turning it off does nothing', () async {
      final s = KaraokeSession(engine: engine, file: MidiFile.parse(song(melody: const {})), pollEvery: const Duration(hours: 1));
      await s.start(SoundfontChoice.bundled);
      engine.calls.clear();
      expect(s.hasMelody, isFalse);
      await s.setMelodyLevel(0);
      expect(engine.calls, isEmpty);
    });
  });

  group('what is kept', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('the melody is on at the start of a song unless the setting says off', () async {
      expect(await melodyAtStart(), isTrue);
      await setMelodyAtStart(false);
      expect(await melodyAtStart(), isFalse);
    });

    test('the melody instruments chosen for a song are kept for that song; none chosen goes back to the guess', () async {
      expect(await MelodyMemory.recall('a.kar'), isNull);
      await MelodyMemory.save('a.kar', {2, 5});
      expect(await MelodyMemory.recall('a.kar'), {2, 5});
      expect(await MelodyMemory.recall('b.kar'), isNull);
      await MelodyMemory.save('a.kar', null);
      expect(await MelodyMemory.recall('a.kar'), isNull);
    });
  });

  group('the player', () {
    late FakeKaraokeEngine engine;
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      engine = FakeKaraokeEngine();
    });

    Future<void> open(WidgetTester tester, Uint8List bytes) async {
      tester.view.physicalSize = const Size(420, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: KaraokePlayerScreen(
          path: '/songs/My_Song.kar',
          engine: engine,
          store: SoundfontStore(folder: () async => throw UnimplementedError()),
          bytes: bytes,
        ),
      ));
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('each tap of the melody button moves its loudness on: 100, 0, 25, 50, 75, 100', (tester) async {
      await open(tester, song(melody: {3}));
      expect(loudest(engine.loaded!)[3], 90);
      expect(find.text('100%'), findsWidgets);
      Future<void> tap() async {
        await tester.tap(find.byKey(const Key('karaoke-melody')).first);
        await tester.pump();
      }

      await tap();
      expect(soundingNotes(engine.loaded!)[3], isNull);
      expect(find.text('0%'), findsWidgets);
      await tap();
      expect(loudest(engine.loaded!)[3], 23);
      await tap();
      await tap();
      expect(loudest(engine.loaded!)[3], 68);
      await tap();
      expect(loudest(engine.loaded!)[3], 90);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('holding it chooses the melody instrument, kept for the song', (tester) async {
      await open(tester, song(melody: {3}));
      await tester.tap(find.byKey(const Key('karaoke-melody')).first);
      await tester.pump();
      await tester.longPress(find.byKey(const Key('karaoke-melody')).first);
      await tester.pumpAndSettle();
      expect(find.text('Which instrument is the melody?'), findsOneWidget);
      expect(find.text('guess'), findsOneWidget);
      await tester.tap(find.byKey(const Key('melody-ch-0')));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
      expect(soundingNotes(engine.loaded!)[0], isNull, reason: 'the piano is silent now too');
      expect(await tester.runAsync(() => MelodyMemory.recall('/songs/My_Song.kar')), {0, 3});
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('with the setting off, the song starts without the melody', (tester) async {
      SharedPreferences.setMockInitialValues({karaokeMelodyKey: false});
      await open(tester, song(melody: {3}));
      expect(soundingNotes(engine.loaded!)[3], isNull);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
