import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/duet.dart';
import 'package:remote_tunes/features/karaoke/karaoke_reservations.dart';
import 'package:remote_tunes/features/karaoke/lyric_stage.dart';
import 'package:remote_tunes/features/karaoke/party_rules.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A line at [ms] of two words, the second a second later.
StageLine _line(int ms, String text) {
  final half = text.indexOf(' ');
  return StageLine([StageWord(ms, '${text.substring(0, half)} '), StageWord(ms + 1000, text.substring(half + 1))]);
}

void main() {
  // Verse 1 (two lines), a pause, the chorus, verse 2, the chorus again.
  final song = [
    _line(0, 'walking down the road'),
    _line(2500, 'under a grey sky'),
    _line(10000, 'we will sing tonight'),
    _line(12500, 'all of us together'),
    _line(20000, 'the city lights are on'),
    _line(22500, 'and no one is asleep'),
    _line(30000, 'we will sing tonight'),
    _line(32500, 'all of us together'),
  ];

  test('by verse: a verse each, and the chorus (lines sung again) for both', () {
    expect(duetParts(song, DuetTurns.verse), [DuetPart.one, DuetPart.one, DuetPart.both, DuetPart.both, DuetPart.two, DuetPart.two, DuetPart.both, DuetPart.both]);
  });

  test('by line: a line each, the chorus for both', () {
    expect(duetParts(song, DuetTurns.line), [DuetPart.one, DuetPart.two, DuetPart.both, DuetPart.both, DuetPart.one, DuetPart.two, DuetPart.both, DuetPart.both]);
  });

  test('a song with no pauses is still shared, two lines each', () {
    final flat = [for (var i = 0; i < 6; i++) _line(i * 2500, 'line number $i here')];
    expect(duetParts(flat, DuetTurns.verse), [DuetPart.one, DuetPart.one, DuetPart.two, DuetPart.two, DuetPart.one, DuetPart.one]);
  });

  test('the lines carry the names, and the TV gets the same from what it is sent', () {
    final lines = duetLinesFrom(song, duetJson(one: 'Ana', two: 'Ben', turns: DuetTurns.verse));
    expect([for (final l in lines) l.singer], ['Ana', 'Ana', 'Both', 'Both', 'Ben', 'Ben', 'Both', 'Both']);
    expect(identical(duetLinesFrom(song, null), song), isTrue);
  });

  test('the queue keeps the partner, shows both, and forgets it with the song', () {
    final res = KaraokeReservations()..reserve('a', by: 'Ana');
    res.setPartner('a', 'Ben');
    expect(res.whoOf('a', 'Host'), 'Ana & Ben');
    res.renameSinger('Ben', 'Benny');
    expect(res.partnerOf('a'), 'Benny');
    expect(res.takeNext(), 'a');
    expect(res.nowWith, 'Benny');
    expect(res.partnerOf('a'), isNull);
    res.setPartner('a', 'X');
    expect(res.partnerOf('a'), isNull, reason: 'only a waiting song becomes a duet');
  });

  test('a duet counts as sung by both, with its score, and neither may score it', () {
    final rules = PartyRules(reservations: KaraokeReservations())..scoring = true;
    rules.addSinger('Cy');
    rules.startSong(title: 'Song', singer: 'Ana', partner: 'Ben');
    expect(rules.shownNow, 'Ana & Ben');
    expect(rules.vote('Ben', 90), isNotNull);
    expect(rules.vote('Cy', 90), isNull);
    final r = rules.finishSong()!;
    expect(r.singer, 'Ana & Ben');
    expect(rules.singers['Ana']!.sung, 1);
    expect(rules.singers['Ben']!.sung, 1);
    expect(rules.singers['Ben']!.scores, [90]);
    expect(rules.singers.containsKey('Ana & Ben'), isFalse);
  });

  testWidgets('on the two rows a duet line has its singer above it, lit in their colour', (t) async {
    SharedPreferences.setMockInitialValues({});
    final at = ValueNotifier(500);
    final lines = duetLines(song, one: 'Ana', two: 'Ben');
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Align(alignment: Alignment.bottomCenter, child: StageTwoLines(lines: lines, position: at, dim: 0.5)))));
    await t.pump();
    expect(find.text('Ana'), findsWidgets);
    expect(find.byKey(const Key('duet-tag-one')), findsWidgets);
    at.value = 20500;
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Ben'), findsWidgets);
  });

  testWidgets('the duet dialog takes a typed name, a known singer, or none', (t) async {
    String? got = 'unset';
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => TextButton(onPressed: () async => got = await askDuetPartner(c, current: 'Ben', known: const ['Cy']), child: const Text('go')))));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('duet-known-Cy')));
    await t.pumpAndSettle();
    expect(got, 'Cy');
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('duet-alone')));
    await t.pumpAndSettle();
    expect(got, '');
  });
}
