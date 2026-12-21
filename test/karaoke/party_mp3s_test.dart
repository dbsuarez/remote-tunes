import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/party_mp3s.dart';
import 'package:remote_tunes/features/share/share_files.dart';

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

  test('MP3s go with the extras, not ticked at first', () {
    expect(shareKinds['MP3s'], isNotNull);
    expect(shareUntickedKinds, containsAll(['BGV', 'MP3s']));
  });
}
