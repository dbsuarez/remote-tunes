import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/party_mp3s.dart';
import 'package:remote_tunes/features/share/share_files.dart';
import 'package:remote_tunes/features/karaoke/melody_memory.dart' show evenLoudnessKey;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('an MP3 is a sound file or a library song; karaoke songs and videos are not', () {
    expect(isPartyMp3('/s/RemoteTunes/MP3s/A - B.mp3'), isTrue);
    expect(isPartyMp3('/s/x/Song.M4A'), isTrue);
    expect(isPartyMp3('mp3:12'), isTrue);
    expect(partyMp3LibraryId('mp3:12'), 12);
    expect(isPartyMp3('/s/RemoteTunes/MyKarMid/song.kar'), isFalse);
    expect(isPartyMp3('yt:abc'), isFalse);
    expect(isPartyMp3('pack:123'), isFalse);
  });

  test('the title and the artist come from "Artist - Title"', () {
    expect(partyMp3NameOf('/x/Orange & Lemons - Heaven Knows - This Angel Has Flown.mp3'),
        (title: 'Heaven Knows - This Angel Has Flown', artist: 'Orange & Lemons'));
    expect(partyMp3NameOf('/x/Just_A_Title.mp3'), (title: 'Just A Title', artist: ''));
  });

  test('the folder and the folders in it, with the library songs that are not the same song again; searched by words', () {
    final dir = Directory.systemTemp.createTempSync('mp3s');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/Bee Gees - How Deep Is Your Love.mp3').writeAsStringSync('x');
    Directory('${dir.path}/OPM').createSync();
    File('${dir.path}/OPM/6cyclemind - Sandalan.m4a').writeAsStringSync('x');
    File('${dir.path}/OPM/notes.txt').writeAsStringSync('x');
    File('${dir.path}/half.mp3.part').writeAsStringSync('x');
    final m = PartyMp3s.of(folder: dir.path, library: [
      (id: 1, title: 'How Deep Is Your Love', artist: 'bee gees'),
      (id: 2, title: 'Vincent', artist: 'Don McLean'),
    ]);
    expect([for (final s in m.songs) s.title], ['How Deep Is Your Love', 'Sandalan', 'Vincent']);
    expect(m.songs.last.path, 'mp3:2');
    expect([for (final s in m.search('deep love', 10)) s.artist], ['Bee Gees']);
    expect([for (final s in m.search('6CYCLEMIND', 10)) s.title], ['Sandalan']);
    expect(m.search('', 10), isEmpty);
    expect(m.known('mp3:2')?.title, 'Vincent');
    expect(PartyMp3s.of(folder: '${dir.path}/none').isEmpty, isTrue);
  });

  test('where an MP3 plays from: the TV\'s copy (same name and size), a Library song, or the phone', () {
    final dir = Directory.systemTemp.createTempSync('mp3src');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/Wheatus - Teenage Dirtbag.mp3')..writeAsStringSync('12345');
    Set<String>? onTv;
    var asked = 0;
    var linked = false;
    final play = PartyMp3Play(list: () => PartyMp3s.none)
      ..tvHas = (() => onTv)
      ..askTv = () {
        if (linked) asked++;
        return linked;
      };
    expect(play.sourceOf('mp3:3'), Mp3Source.library);
    expect(play.sourceOf(file.path), Mp3Source.phone, reason: 'no TV');
    onTv = {partyMp3Key('wheatus - teenage dirtbag.mp3', 4)};
    expect(play.sourceOf(file.path), Mp3Source.phone, reason: 'another size: another file');
    onTv = {partyMp3Key('Wheatus - Teenage Dirtbag.mp3', 5)};
    expect(play.sourceOf(file.path), Mp3Source.tv);
    expect(PartyMp3Play(list: () => PartyMp3s.none, onTvAlways: true).sourceOf(file.path), Mp3Source.tv, reason: 'the TV\'s own party');
    // Asked at most every half minute, and an ask with no TV linked does not count.
    final t = DateTime(2026, 12, 21, 20);
    play.refreshTv(now: t);
    expect(asked, 0);
    linked = true;
    play.refreshTv(now: t.add(const Duration(seconds: 1)));
    play.refreshTv(now: t.add(const Duration(seconds: 10)));
    expect(asked, 1);
    play.refreshTv(now: t.add(const Duration(seconds: 40)));
    expect(asked, 2);
  });

  test('even loudness: a loud MP3 is turned down (never a quiet one up), measured once a file and kept; a Library song uses its gain', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = Directory.systemTemp.createTempSync('mp3even');
    addTearDown(() => dir.deleteSync(recursive: true));
    final loud = File('${dir.path}/A - Loud.mp3')..writeAsStringSync('xx');
    final quiet = File('${dir.path}/B - Quiet.mp3')..writeAsStringSync('xx');
    final measured = <String>[];
    PartyMp3Play make() => PartyMp3Play(
          list: () => PartyMp3s.of(folder: dir.path),
          measure: (path) async {
            measured.add(path.split(RegExp(r'[\\/]')).last);
            return path.contains('Loud') ? -10.0 : -24.0; // -8 dB and +6 dB from the -18 LUFS aim
          },
          libraryFile: (id) async => loud,
          libraryGain: (id) async => id == 1 ? -6.0 : null,
        );
    final play = make();
    final both = await Future.wait([play.evenOf(loud.path), play.evenOf(loud.path)]);
    expect(both[0], closeTo(0.398, 0.001));
    expect(both[1], both[0]);
    expect(await play.evenOf(quiet.path), 1.0, reason: 'never turned up');
    expect(measured, ['A - Loud.mp3', 'B - Quiet.mp3'], reason: 'once each, even asked twice at once');
    // Kept: another party (another start) does not measure again.
    expect(await make().evenOf(loud.path), closeTo(0.398, 0.001));
    expect(measured.length, 2);
    // A changed file is measured again.
    loud.writeAsStringSync('xxxxx');
    expect(await make().evenOf(loud.path), closeTo(0.398, 0.001));
    expect(measured.length, 3);
    // A Library song: its own gain; with none, its file is measured.
    expect(await play.evenOf('mp3:1'), closeTo(0.501, 0.001));
    expect(await make().evenOf('mp3:2'), closeTo(0.398, 0.001));
    // The switch off: as it is, nothing measured.
    SharedPreferences.setMockInitialValues({evenLoudnessKey: false});
    final off = make();
    expect(await off.evenOf(quiet.path.replaceAll('Quiet', 'Loud')), 1.0);
    expect(measured.length, 3);
  });

  test('MP3s go with the extras, not ticked at first', () {
    expect(shareKinds['MP3s'], isNotNull);
    expect(shareUntickedKinds, containsAll(['BGV', 'MP3s']));
  });
}
