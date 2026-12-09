import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_intake.dart';
import 'package:remote_tunes/features/karaoke/song_pack.dart';

import 'midi_file_test.dart' show smf;

Uint8List midi({String? title, String? artist}) => smf(metas: [
      if (title != null) (0, 1, '@T$title'),
      if (artist != null) (0, 1, '@T$artist'),
      for (var i = 0; i < 10; i++) (480 + i * 10, 5, 'w$i '),
    ]);

void main() {
  late Directory dir;
  late Directory mine;
  late SongPack pack;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('intake');
    mine = Directory('${dir.path}/MyKarMid')..createSync();
    // A pack with two songs, numbers 1 and 20.
    final src = Directory('${dir.path}/src')..createSync();
    File('${src.path}/000001 - Boom Boom - Venga Boys.mid').writeAsBytesSync(midi());
    File('${src.path}/000020 - Hark The Herald - Christmas Song.mid').writeAsBytesSync(midi());
    await buildSongPack(src, Directory('${dir.path}/out'));
    pack = await SongPack.open('${dir.path}/out/$packIndexName');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  File add(String name, Uint8List bytes) => File('${mine.path}/$name')..writeAsBytesSync(bytes);
  List<String> names(Directory d) => d.listSync().whereType<File>().map((f) => f.path.split(RegExp(r'[\\/]')).last).toList()..sort();

  test('the same song written another way is recognised', () {
    expect(songKey('Venga Boys - Boom Boom'), songKey('Boom_Boom - Venga Boys (2)'));
    expect(songKey('The Beatles - Help!'), songKey('help beatles'));
    expect(songKey('Alpha'), isNot(songKey('Beta')));
  });

  test('a song already in the pack goes to rejected, a new one is numbered after the highest number and renamed', () async {
    add('Venga_Boys_-_Boom_Boom.kar', midi());
    add('Queen - Bohemian Rhapsody.kar', midi());
    add('Abba - Waterloo.mid', midi());
    final r = await sortMyKarMid(mine, pack: pack);
    expect(r.rejected, 1);
    expect(r.added, 2);
    expect(names(mine), ['000021 - Waterloo - Abba.mid', '000022 - Bohemian Rhapsody - Queen.kar']);
    expect(names(Directory('${mine.path}/rejected')), ['Venga_Boys_-_Boom_Boom.kar']);
    expect(r.songs.map((p) => customNumberOf(p)), [21, 22]);
  });

  test('tags give the title and artist when the file has them', () async {
    add('whatever.kar', midi(title: 'Dancing Queen', artist: 'ABBA'));
    await sortMyKarMid(mine, pack: pack);
    expect(names(mine), ['000021 - Dancing Queen - ABBA.kar']);
  });

  test('numbered files are left alone the next time, and a copy of a song added earlier is rejected', () async {
    add('Queen - Bohemian Rhapsody.kar', midi());
    await sortMyKarMid(mine, pack: pack);
    add('Bohemian Rhapsody - Queen.mid', midi());
    final again = await sortMyKarMid(mine, pack: pack);
    expect(again.added, 0);
    expect(again.rejected, 1);
    expect(names(mine), ['000021 - Bohemian Rhapsody - Queen.kar']);
    final third = await sortMyKarMid(mine, pack: pack);
    expect((third.added, third.rejected), (0, 0));
    expect(third.songs.length, 1);
  });

  test('a file that is not MIDI is moved to rejected, and nothing happens when there is no folder', () async {
    add('notes.kar', Uint8List.fromList([1, 2, 3]));
    final r = await sortMyKarMid(mine, pack: pack);
    expect(r.unreadable, 1);
    expect(r.songs, isEmpty);
    expect(names(Directory('${mine.path}/rejected')), ['notes.kar']);
    final none = await sortMyKarMid(Directory('${dir.path}/nothing'), pack: pack);
    expect(none.songs, isEmpty);
  });

  test('without a pack the numbers start at 1', () async {
    add('A - Song.kar', midi());
    final r = await sortMyKarMid(mine);
    expect(names(mine), ['000001 - Song - A.kar']);
    expect(r.added, 1);
  });
}
