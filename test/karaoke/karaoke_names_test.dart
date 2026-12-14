import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_names_screen.dart';
import 'package:remote_tunes/features/karaoke/karaoke_names.dart';
import 'package:remote_tunes/features/karaoke/midi_file.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'karaoke_intake_test.dart' show midi;

const _dir = '/s/RemoteTunes/MyKarMid';

SongFileInfo _f(String name, {String? title, String? artist}) => SongFileInfo('$_dir/$name', tagTitle: title, tagArtist: artist);

final _known = KnownSongs([
  (title: 'All Out of Love', artist: 'Air Supply'),
  (title: 'Making Love Out of Nothing at All', artist: 'Air Supply'),
  (title: 'Firework', artist: 'Katy Perry'),
  (title: 'Huling El Bimbo', artist: 'Eraserheads'),
  (title: 'Tuloy Pa Rin', artist: 'Siakol'),
  (title: 'Same Name', artist: 'One'),
  (title: 'Same Name', artist: 'Two'),
  (title: 'Same Name', artist: 'Three'),
  (title: 'Video Killed the Radio Star', artist: 'The Buggles'),
  (title: 'Iris', artist: 'Goo Goo Dolls'),
  (title: 'When I Fall in Love', artist: 'Nat King Cole'),
  (title: 'Grenade', artist: 'Bruno Mars'),
  (title: 'Other', artist: 'Kesha'),
  (title: 'Other', artist: 'All 4 One'),
]);

NameFix? _one(String name, {String? title, String? artist, KnownSongs? known, bool capitals = true, List<SongFileInfo> others = const []}) {
  final all = [_f(name, title: title, artist: artist), ...others];
  return proposeNameFixes(all, known ?? _known, capitals: capitals).where((f) => f.path == '$_dir/$name').firstOrNull;
}

void main() {
  group('reading names', () {
    test('an artist of the song pack on the title side is moved to the artist side', () {
      final f = _one('000101 - Air Supply - All out of love.mid')!;
      expect(f.title, 'All Out of Love');
      expect(f.artist, 'Air Supply');
      expect(f.sure, isTrue);
      expect(f.fileName, '000101 - All Out of Love - Air Supply.mid');
    });

    test('a song of the pack gives its own title and artist', () {
      final f = _one('000200 - katy perry - FIREWORK.kar')!;
      expect((f.title, f.artist), ('Firework', 'Katy Perry'));
      expect(f.why, NameWhy.pack);
    });

    test('a name that is on the title side of two songs is the artist', () {
      final others = [_f('120136 - Esremborak - Tenchu.kar')];
      final f = _one('120134 - Esremborak - Mahal Magmahal.kar', others: others, known: KnownSongs(const []))!;
      expect((f.title, f.artist), ('Mahal Magmahal', 'Esremborak'));
      expect(f.sure, isTrue);
      expect(f.why, NameWhy.repeated);
    });

    test('the title and artist written in the file say which is which', () {
      final f = _one('120131 - Gehlee - Closer.kar', title: 'Closer', artist: 'Gehlee', known: KnownSongs(const []))!;
      expect((f.title, f.artist), ('Closer', 'Gehlee'));
      expect(f.why, NameWhy.tags);
    });

    test('a song with no artist gets the one of the pack when only one song has that title', () {
      final f = _one('000300 - Huling El Bimbo.kar')!;
      expect((f.title, f.artist), ('Huling El Bimbo', 'Eraserheads'));
      expect(_one('000301 - Same Name.kar'), isNull);
    });

    test('a dash with no spaces splits when one side is a known artist', () {
      final f = _one('000500 - Bakit Ba-Siakol.kar')!;
      expect((f.title, f.artist), ('Bakit Ba', 'Siakol'));
      expect(_one('000501 - Araw-Araw Gabi-gabi.kar', capitals: false), isNull);
    });

    test('capitals, copies and brackets are tidied', () {
      expect(_one('000301 - BAKIT KUNG SINO PA.kar')!.title, 'Bakit Kung Sino Pa');
      expect(_one('000302 - Ipagpatawad Mo(1).kar')!.title, 'Ipagpatawad Mo');
      expect(_one('000303 - Banana Boat Song ( Day-O ) - Harry Belafonte.kar')!.title, 'Banana Boat Song (Day-O)');
      expect(_one('000304 - Hard to say Im sorry - Chicago.kar')!.title, 'Hard to Say Im Sorry');
      expect(_one('000305 - ako ang bagyo - shean.kar')!.fileName, '000305 - Ako ang Bagyo - Shean.kar');
    });

    test('with capitals off the words keep their letters', () {
      expect(_one('000304 - Hard to say Im sorry - Chicago.kar', capitals: false), isNull);
      expect(_one('000101 - Air Supply - All out of love.mid', capitals: false, known: KnownSongs(const [(title: 'Other', artist: 'Air Supply')]))!.title,
          'All out of love');
    });

    test('a name that is right already is not listed', () {
      expect(_one('000400 - Firework - Katy Perry.kar', title: 'Firework', artist: 'Katy Perry'), isNull);
      expect(_one('000401 - Foo Bar - Baz Qux.kar', known: KnownSongs(const [])), isNull);
    });

    test('a name that cannot be told apart is listed as a guess when something else changes', () {
      final f = _one('000402 - FOO BAR - BAZ QUX.kar', known: KnownSongs(const []))!;
      expect((f.title, f.artist), ('Foo Bar', 'Baz Qux'));
      expect(f.sure, isFalse);
      expect(f.swapped().title, 'Baz Qux');
      expect(f.swapped().fileName, '000402 - Baz Qux - Foo Bar.kar');
    });

    test('credits written after the song are left out', () {
      (String, String) read(String name) {
        final f = _one(name, known: _known)!;
        return (f.title, f.artist);
      }

      expect(read('111872 - THE BUGGLES - VIDEO KILLED THE RADIOSTAR (1979) - (Words & music B. WooleyT. HornG. Downes).mid'),
          ('Video Killed the Radiostar', 'The Buggles'));
      expect(read('111874 - How do I live without you - Leann Rimes kar L-S Ouellet.kar'), ('How Do I Live Without You', 'Leann Rimes'));
      expect(read('111876 - I want you - Karaoke by Elyse Granger.kar'), ('I Want You', ''));
      expect(read('111877 - Goo Goo Dolls - Iris (tema do Filme) - Kar by Bárbara Moraes.kar'), ('Iris', 'Goo Goo Dolls'));
      expect(read('111878 - Up Where We Belong - Joe Cocker & Jennifer Warnes - Kar - Bunty Pritchard Jones. Feb. 2000..mid'),
          ('Up Where We Belong', 'Joe Cocker & Jennifer Warnes'));
      expect(read('111882 - When You Believe - by Mariah Carey & Whitney Houston.kar'), ('When You Believe', 'Mariah Carey & Whitney Houston'));
      expect(read('111883 - MMMBop by Hanson - kar by Mike M.kar'), ('MMMBop', 'Hanson'));
      expect(read('111886 - Laklak - Teeth byELOCAMPO.kar'), ('Laklak', 'Teeth'));
      expect(read('111887 - The Boxer (SimonGarfunkle) - Seq. by Marc Pellerin Kar by Zap!!!!hehehe.mid'), ('The Boxer (SimonGarfunkle)', ''));
      expect(read('111888 - Somewhere Out There - CP000003 - By James Horner, Barry Mann, and Cynthia Weil.kar'), ('Somewhere Out There', ''));
      expect(read('111890 - WHEN I FALL IN LOVE - Music Victor Young Words Edward Heyman.kar'), ('When I Fall in Love', 'Nat King Cole'));
    });

    test('a known artist counts more than what the file says', () {
      final f = _one('111872 - THE BUGGLES - VIDEO KILLED THE RADIOSTAR (1979).mid', title: 'THE BUGGLES', artist: 'VIDEO KILLED THE RADIOSTAR (1979)')!;
      expect((f.title, f.artist), ('Video Killed the Radiostar', 'The Buggles'));
    });

    test('"by" after the artist is a credit', () {
      final f = _one("111885 - Don't Know What to Say - Ric Segreto - by Andy Rocafort.kar", known: KnownSongs(const []))!;
      expect((f.title, f.artist), ("Don't Know What to Say", 'Ric Segreto'));
    });

    test('names with more parts: who made the file and web sites are left out', () {
      (String, String) read(String name, {String? t, String? a}) {
        final f = _one(name, title: t, artist: a)!;
        return (f.title, f.artist);
      }

      expect(read('000042 - Billionaire - Bruno Mars (Travie McCoy) - Eldeen - WarezX10.blogspot.com.kar'), ('Billionaire', 'Bruno Mars (Travie McCoy)'));
      expect(read('000044 - Blow - Kesha - Eldeen.kar', t: 'Blow', a: 'Kesha - Eldeen'), ('Blow', 'Kesha'));
      expect(read('000122 - All 4 One - I swear - Soft Karaoke by.kar', t: 'x', a: 'y'), ('I Swear', 'All 4 One'));
      expect(read('000232 - Pangako Sa Iyo - httppinoyville.ionichost.com.kar'), ('Pangako Sa Iyo', ''));
      expect(read('000006 - Title Come What May (1982) - Artist Air Supply.mid'), ('Come What May', 'Air Supply'));
      expect(read('000053 - Make It With You Bread (1970) - Karaoked by Jim Smith.mid'), ('Make It With You Bread', ''));
      expect(read('000145 - Just the way you are - Bruno Mars by ej0819.kar'), ('Just the Way You Are', 'Bruno Mars'));
      expect(read('000093 - Karaoke Every Teardrop is a Waterfall - Coldplay - Eldeen - warezx10.blogspot.com.kar'), ('Every Teardrop Is a Waterfall', 'Coldplay'));
    });

    test('a name the other files have written in them is not taken for an artist', () {
      final others = [for (var i = 0; i < 3; i++) _f('00070$i - Song $i - Eldeen.kar', title: 'Song $i', artist: 'Eldeen')];
      final f = _one('000189 - Moves like Jagger - Maroon5 - Eldeen.kar', others: others, known: KnownSongs(const []))!;
      expect((f.title, f.artist), ('Moves Like Jagger', 'Maroon5'));
    });

    test('a dash with a space on one side only, and "sung by"', () {
      expect((_one('000313 - Viva la vida- Bruno Mars.kar')!.title), 'Viva La Vida');
      expect((_one('000238 - Rolling into deep -Bruno Mars.kar')!.artist), 'Bruno Mars');
      final f = _one('000302 - TILL I MET YOU - Sung by Kuh Ledesma.kar', known: KnownSongs(const []))!;
      expect((f.title, f.artist), ('Till I Met You', 'Kuh Ledesma'));
      expect(_one('000058 - title - author.kar', known: KnownSongs(const []))!.title, 'Title - Author');
    });

    test('one word in capitals stays so', () {
      expect(capitalise('E.T'), 'E.T');
      expect(capitalise('ABBA'), 'ABBA');
      expect(capitalise('DAFT PUNK'), 'Daft Punk');
    });

    test('only numbered songs of the folder are looked at', () {
      expect(proposeNameFixes([_f('air supply - all out of love.mid')], _known), isEmpty);
    });
  });

  group('changing the files', () {
    late Directory tmp;
    late Directory mine;
    late Directory undo;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('names');
      mine = Directory('${tmp.path}/MyKarMid')..createSync();
      undo = Directory('${tmp.path}/undo');
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    test('the title and artist go into the file and its name; saved lists follow the new name; undo puts all back', () async {
      final old = '${mine.path}/000101 - Air Supply - All out of love.mid';
      final bytes = midi();
      File(old).writeAsBytesSync(bytes);
      SharedPreferences.setMockInitialValues({
        'karaoke_playlists': jsonEncode([
          {'id': 'a', 'name': 'Mine', 'songs': [old, '$old.x']}
        ]),
        'party_key_memory': jsonEncode({old: 2}),
        'some_list': [old, 'other'],
        'plain': old,
      });
      final fix = proposeNameFixes([SongFileInfo(old)], _known).single;
      final moves = await applyNameFixes([fix], undoDir: undo);
      final now = '${mine.path}/000101 - All Out of Love - Air Supply.mid';
      expect(moves, {old: now});
      expect(File(old).existsSync(), isFalse);
      final read = MidiFile.parse(File(now).readAsBytesSync(), fallbackTitle: '');
      expect((read.title, read.artist), ('All Out of Love', 'Air Supply'));

      final prefs = await SharedPreferences.getInstance();
      expect(jsonDecode(prefs.getString('karaoke_playlists')!)[0]['songs'], [now, '$old.x']);
      expect(jsonDecode(prefs.getString('party_key_memory')!), {now: 2});
      expect(prefs.getStringList('some_list'), [now, 'other']);
      expect(prefs.getString('plain'), now);
      expect(hasNameUndo(undo), isTrue);

      expect(await undoNameFixes(undo), 1);
      expect(File(now).existsSync(), isFalse);
      expect(File(old).readAsBytesSync(), bytes);
      expect(prefs.getString('plain'), old);
      expect(jsonDecode(prefs.getString('party_key_memory')!), {old: 2});
      expect(hasNameUndo(undo), isFalse);
    });

    test('a name in use gets a number', () async {
      SharedPreferences.setMockInitialValues({});
      final a = '${mine.path}/000101 - Air Supply - All out of love.mid';
      File(a).writeAsBytesSync(midi());
      File('${mine.path}/000101 - All Out of Love - Air Supply.mid').writeAsBytesSync(midi());
      final moves = await applyNameFixes(proposeNameFixes([SongFileInfo(a)], _known), undoDir: undo);
      expect(moves[a], '${mine.path}/000101 - All Out of Love - Air Supply (2).mid');
    });

    test('a file that cannot be read is left alone', () async {
      SharedPreferences.setMockInitialValues({});
      final a = '${mine.path}/000101 - Air Supply - All out of love.mid';
      File(a).writeAsStringSync('not a song');
      final moves = await applyNameFixes(proposeNameFixes([SongFileInfo(a)], _known), undoDir: undo);
      expect(moves, isEmpty);
      expect(File(a).existsSync(), isTrue);
    });

    test('a song whose title and artist were changed by hand takes their name', () async {
      final a = '${mine.path}/000120 - Gehlee - Closer.kar';
      File(a).writeAsBytesSync(midi(title: 'Closer', artist: 'Gehlee'));
      SharedPreferences.setMockInitialValues({'plain': a});
      final now = await nameFileAfterTags(a);
      expect(now, '${mine.path}/000120 - Closer - Gehlee.kar');
      expect(File(now).existsSync(), isTrue);
      expect((await SharedPreferences.getInstance()).getString('plain'), now);
      expect(await nameFileAfterTags(now), now);
      final other = '${mine.path}/song.kar';
      File(other).writeAsBytesSync(midi(title: 'X', artist: 'Y'));
      expect(await nameFileAfterTags(other), other);
    });

    test('readSongFiles gives the title and artist written in each file', () async {
      final a = '${mine.path}/000101 - x.mid';
      File(a).writeAsBytesSync(midi(title: 'Closer', artist: 'Gehlee'));
      final got = await readSongFiles([a]);
      expect((got.single.tagTitle, got.single.tagArtist), ('Closer', 'Gehlee'));
    });
  });

  group('the screen', () {
    Future<List<List<NameFix>>> open(WidgetTester tester, {List<SongFileInfo>? files}) async {
      final applied = <List<NameFix>>[];
      final list = files ??
          [
            _f('000101 - Air Supply - All out of love.mid'),
            _f('000402 - FOO BAR - BAZ QUX.kar'),
            _f('000400 - Firework - Katy Perry.kar', title: 'Firework', artist: 'Katy Perry'),
          ];
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(c).push(MaterialPageRoute<bool>(
                builder: (_) => KaraokeNamesScreen(
                  paths: [for (final f in list) f.path],
                  known: _known,
                  undoDir: Directory('${Directory.systemTemp.path}/no-such-undo-dir'),
                  read: (_) async => list,
                  apply: (fixes) async {
                    applied.add(fixes);
                    return {};
                  },
                ),
              )),
              child: const Text('go'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      return applied;
    }

    testWidgets('lists the songs to change and writes the ticked ones, swapped as asked', (tester) async {
      final applied = await open(tester);
      expect(find.text('All Out of Love — Air Supply'), findsOneWidget);
      expect(find.text('Foo Bar — Baz Qux'), findsOneWidget);
      expect(find.textContaining('Check: is the artist'), findsOneWidget);
      expect(find.byKey(const Key('names-row-2')), findsNothing);

      await tester.tap(find.byKey(const Key('names-swap-1')));
      await tester.pump();
      expect(find.text('Baz Qux — Foo Bar'), findsOneWidget);
      await tester.tap(find.byKey(const Key('names-row-0')));
      await tester.pump();
      expect(find.text('Change 1 song'), findsOneWidget);

      await tester.tap(find.byKey(const Key('names-apply')));
      await tester.pumpAndSettle();
      expect(applied.single.map((f) => f.fileName), ['000402 - Baz Qux - Foo Bar.kar']);
      expect(find.byType(KaraokeNamesScreen), findsNothing);
    });

    testWidgets('a name changed by hand stays when the capitals switch is turned off', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('names-edit-1')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('names-edit-title')), 'Foo');
      await tester.enterText(find.byKey(const Key('names-edit-artist')), 'Bar');
      await tester.tap(find.byKey(const Key('names-edit-ok')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('names-capitals')));
      await tester.pumpAndSettle();
      expect(find.text('Foo — Bar'), findsOneWidget);
      expect(find.textContaining('Changed by you'), findsOneWidget);
    });

    testWidgets('says so when every name is right', (tester) async {
      await open(tester, files: [_f('000400 - Firework - Katy Perry.kar', title: 'Firework', artist: 'Katy Perry')]);
      expect(find.textContaining('look right'), findsOneWidget);
      expect(find.byKey(const Key('names-apply')), findsNothing);
    });
  });
}
