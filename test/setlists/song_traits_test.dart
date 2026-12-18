import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/party_history.dart';
import 'package:remote_tunes/features/karaoke/party_server.dart';
import 'package:remote_tunes/features/setlists/setlist_maker.dart';
import 'package:remote_tunes/features/setlists/setlist_sources.dart';
import 'package:remote_tunes/features/setlists/song_traits.dart';
import 'package:shared_preferences/shared_preferences.dart';

List<int> _vlq(int v) {
  final out = [v & 0x7f];
  v >>= 7;
  while (v > 0) {
    out.insert(0, (v & 0x7f) | 0x80);
    v >>= 7;
  }
  return out;
}

List<int> _track(List<(int, List<int>)> events) {
  events.sort((a, b) => a.$1.compareTo(b.$1));
  final body = <int>[];
  var last = 0;
  for (final (tick, bytes) in events) {
    body
      ..addAll(_vlq(tick - last))
      ..addAll(bytes);
    last = tick;
  }
  body.addAll([0, 0xFF, 0x2F, 0]);
  return [...'MTrk'.codeUnits, (body.length >> 24) & 255, (body.length >> 16) & 255, (body.length >> 8) & 255, body.length & 255, ...body];
}

/// A song at 120 beats a minute (480 ticks a beat): a word on each of [pitches], the melody (channel 3) singing it for [beats]
/// beats; words from [lines] (one line each) when given.
Uint8List song(List<int> pitches, {double beats = 1, List<String>? lines}) {
  final step = (480 * beats).round();
  final words = lines ?? [for (var i = 0; i < pitches.length; i++) 'la'];
  return Uint8List.fromList([
    ...'MThd'.codeUnits, 0, 0, 0, 6, 0, 1, 0, 3, 480 >> 8, 480 & 255,
    ..._track([(0, [0xFF, 0x51, 3, 0x07, 0xA1, 0x20])]),
    ..._track([
      for (var w = 0; w < words.length; w++) (w * step, [0xFF, 0x05, words[w].length + 1, ...'/${words[w]}'.codeUnits]),
    ]),
    ..._track([
      (0, [0xC0 | 3, 73]),
      for (var w = 0; w < pitches.length; w++) ...[
        (w * step, [0x93, pitches[w], 90]),
        (w * step + step - 10, [0x83, pitches[w], 0]),
      ],
    ]),
  ]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a duet by its name: two singers, "Duet" in the title; not a band', () {
    for (final (title, artist) in [
      ('Endless Love', 'Lionel Richie & Diana Ross'),
      ('Islands in the Stream', 'Kenny Rogers and Dolly Parton'),
      ('Shallow', 'Lady Gaga feat. Bradley Cooper'),
      ('Kahit Kailan', 'Ariel Rivera / Regine Velasquez'),
      ('The Prayer (Duet)', 'Celine Dion'),
      ('Sana Ngayong Pasko', 'Ariel Rivera with Regine Velasquez'),
    ]) {
      expect(duetByName(title, artist), isTrue, reason: artist);
    }
    for (final (title, artist) in [
      ('September', 'Earth, Wind & Fire'),
      ('Hold My Hand', 'Hootie & the Blowfish'),
      ('Get Down Tonight', 'KC and the Sunshine Band'),
      ('My Way', 'Frank Sinatra'),
      ('Kiss Me', 'Sixpence None the Richer'),
      ('Ain\'t No Mountain', ''),
      ('Big Love', 'Andrew & Sons'),
    ]) {
      expect(duetByName(title, artist), isFalse, reason: artist);
    }
  });

  test('a duet by its words: a man\'s and a woman\'s part, "Duet", or "Both" with another part', () {
    expect(hasDuetMarks(['M: When I first saw you', 'F: I knew', 'Both: forever']), isTrue);
    expect(hasDuetMarks(['(Male) Ikaw', '(Female) at ako']), isTrue);
    expect(hasDuetMarks(['[Duet] Together']), isTrue);
    expect(hasDuetMarks(['Lalaki: Ikaw', 'Babae: Ako']), isTrue);
    expect(hasDuetMarks(['Me and you', 'Forever more', 'Mmm baby']), isFalse, reason: 'words that start with an M are no marks');
    expect(hasDuetMarks(['M: alone']), isFalse, reason: 'one part only');
  });

  test("a song's traits: its tempo, its melody's top and low end, and how long it holds high notes", () {
    final easy = traitsOf(song([60, 62, 64, 62, 60, 62, 64, 65]))!;
    expect(easy.bpm, closeTo(120, 0.5));
    expect(easy.top, 65);
    expect(easy.low, 60);
    expect(easy.highSeconds, 0, reason: 'half-second notes are not long high notes');
    // A big song: from 55 up to 79, holding the top notes 2 beats (1 s) each.
    final big = traitsOf(song([55, 60, 64, 67, 72, 76, 79, 79, 77, 79], beats: 2))!;
    expect(big.top, 79);
    expect(big.low, 55);
    expect(big.highSeconds, greaterThan(3));
    expect(big.power!, greaterThan(easy.power!));
    expect(traitsOf(Uint8List.fromList([1, 2, 3])), isNull);
    // Kept and read back the same.
    final again = SongTraits.fromJson(big.toJson())!;
    expect((again.top, again.low, again.highSeconds, again.seconds), (big.top, big.low, big.highSeconds, big.seconds));
  });

  test('the traits are read once and kept in a file; a changed song is read again', () async {
    final dir = await Directory.systemTemp.createTemp('traits');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/t.json');
    var reads = 0;
    final stamps = {'a': '1', 'b': '1'};
    TraitStore store() => TraitStore(
          file: file,
          read: (p) async {
            reads++;
            return song(p == 'a' ? [60, 64, 67, 64, 60, 64, 67, 64] : [55, 60, 67, 72, 79, 79, 77, 79], beats: 2);
          },
          stampOf: (p) async => stamps[p]!,
        );
    final first = await store().traitsFor(['a', 'b']);
    expect(first['b']!.top, 79);
    expect(reads, 2);
    final seen = <(int, int)>[];
    final kept = await store().traitsFor(['a', 'b'], progress: (d, n) => seen.add((d, n)));
    expect(reads, 2, reason: 'a new store reads the file, not the songs');
    expect(kept['a']!.top, 67);
    expect(seen.last, (2, 2));
    stamps['a'] = '2';
    await store().traitsFor(['a', 'b']);
    expect(reads, 3, reason: 'only the changed song');
  });

  test('Duets and Birit: found by the app, and the owner\'s say comes first', () async {
    SharedPreferences.setMockInitialValues({});
    final songs = [
      const PartySong(number: 1, title: 'Endless Love', artist: 'Lionel Richie & Diana Ross', path: 'duet-by-name'),
      const PartySong(number: 2, title: 'Pag-ibig', artist: 'Someone', path: 'duet-by-words'),
      for (var i = 0; i < 18; i++) PartySong(number: 10 + i, title: 'Easy $i', artist: 'Singer $i', path: 'easy-$i'),
      const PartySong(number: 40, title: 'I Will Always Love You', artist: 'Whitney Houston', path: 'big'),
      const PartySong(number: 41, title: 'Easy but marked', artist: 'Me', path: 'marked'),
    ];
    final store = TraitStore(
      read: (p) async => switch (p) {
        'duet-by-words' => song([60, 62, 64, 65], lines: ['M: Ikaw', 'F: at ako', 'Both: tayo', 'na']),
        'big' => song([55, 60, 64, 67, 72, 76, 79, 79, 77, 79], beats: 2),
        _ => song([60, 62, 64, 62, 60, 62, 64, 72]),
      },
      stampOf: (p) async => p,
    );
    final marks = await SongMarks.load();
    await marks.mark('marked', birit: true, yes: true);
    await marks.mark('duet-by-name', birit: false, yes: false);
    final all = await karaokeAllSetlistSongs(songs: songs, sung: const <SungSong>[], store: store, marks: marks);
    Set<Object> where(bool Function(SetlistSong s) test) => {for (final s in all) if (test(s)) s.key};
    expect(where((s) => s.duet), {'duet-by-words'}, reason: 'Endless Love was taken out by the owner');
    expect(where((s) => s.birit), containsAll(<Object>['big', 'marked']));
    expect(where((s) => s.birit).length, 5, reason: 'the hardest 15% of the 21 with a wide melody (4), and the one put in by hand');
    final birit = makeSetlist(SetlistKind.birit, all, random: Random(1));
    expect(birit.last.key, 'big', reason: 'from moderate to the hardest');
    expect(makeSetlist(SetlistKind.duets, all, random: Random(1)).map((s) => s.key), ['duet-by-words']);
    // Kept for the next time.
    final again = await SongMarks.load();
    expect((again.birit('marked'), again.duet('duet-by-name'), again.duet('x')), (true, false, null));
  });
}
