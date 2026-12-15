import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_library.dart' show songNameOf, songSubtitleOf, defaultKaraokeFolder;
import 'package:remote_tunes/features/karaoke/song_pack.dart';

void main() {
  test('file names give number, title and artist', () {
    final a = parseSongFileName("000006 - (I've Had) The Time Of My Life - Bill Medley, Jennifer Warnes.mid")!;
    expect((a.number, a.title, a.artist), (6, "(I've Had) The Time Of My Life", 'Bill Medley, Jennifer Warnes'));
    final b = parseSongFileName('000145 - Just A Title.kar')!;
    expect((b.number, b.title, b.artist), (145, 'Just A Title', ''));
    final c = parseSongFileName('000020 - 1, 2, 3 - Gigi D\'Agostino.mid')!;
    expect((c.title, c.artist), ('1, 2, 3', "Gigi D'Agostino"));
    expect(parseSongFileName('no number.mid'), isNull);
  });

  test('a pack keeps every song and gives the same bytes back, scrambled on disk', () async {
    final dir = await Directory.systemTemp.createTemp('pack_test');
    try {
      final src = Directory('${dir.path}/src')..createSync();
      final bodies = <int, Uint8List>{};
      for (final (n, name) in [(2, '000002 - Boom Boom - Venga Boys.mid'), (145, '000145 - Hark - Christmas Song.mid'), (9, '000009 - Solo.kar')]) {
        final body = Uint8List.fromList([...'MThd'.codeUnits, for (var i = 0; i < 3000; i++) (i * n + 7) % 251]);
        bodies[n] = body;
        File('${src.path}/$name').writeAsBytesSync(body);
      }
      File('${src.path}/readme.txt').writeAsStringSync('not a song');
      File('${src.path}/nonumber.mid').writeAsBytesSync([1, 2, 3]);
      final skipped = <String>[];
      final count = await buildSongPack(src, Directory('${dir.path}/out'), skipped: skipped);
      expect(count, 3);
      expect(skipped, ['nonumber.mid']);

      final pack = await SongPack.open('${dir.path}/out/$packIndexName');
      expect(pack.songs.map((s) => s.number), [2, 9, 145]);
      expect(pack.byNumber(145)!.label, 'Hark - Christmas Song');
      expect(pack.byPath('pack:000009')!.title, 'Solo');
      for (final n in bodies.keys) {
        expect(await pack.bytes(n), bodies[n]);
      }
      // Not readable by looking at the file.
      final raw = File('${dir.path}/out/$packDataName').readAsBytesSync();
      expect(String.fromCharCodes(raw).contains('MThd'), isFalse);
      await expectLater(pack.bytes(77), throwsA(isA<SongPackException>()));
    } finally {
      await dir.delete(recursive: true);
    }
  });

  test('a pack and an index that do not match are refused', () async {
    final dir = await Directory.systemTemp.createTemp('pack_test2');
    try {
      for (final sub in ['a', 'b']) {
        final src = Directory('${dir.path}/$sub/src')..createSync(recursive: true);
        File('${src.path}/000001 - X - Y.mid').writeAsBytesSync([1, 2, 3, 4]);
        await buildSongPack(src, Directory('${dir.path}/$sub/out'));
      }
      File('${dir.path}/b/out/$packDataName').copySync('${dir.path}/a/out/$packDataName');
      await expectLater(SongPack.open('${dir.path}/a/out/$packIndexName'), throwsA(isA<SongPackException>()));
    } finally {
      await dir.delete(recursive: true);
    }
  });

  test('the lists name and read a song of the pack by its pack: path', () async {
    final dir = await Directory.systemTemp.createTemp('pack_test3');
    try {
      final src = Directory('${dir.path}/src')..createSync();
      File('${src.path}/000145 - Hark - Christmas Song.mid').writeAsBytesSync([...'MThd'.codeUnits, 9, 9]);
      await buildSongPack(src, Directory('${dir.path}/out'));
      SongPack.current = await SongPack.open('${dir.path}/out/$packIndexName');
      expect(songNameOf('pack:000145'), 'Hark - Christmas Song');
      expect(songSubtitleOf('pack:000145'), '000145 · Christmas Song');
      expect(await readSongBytes('pack:000145'), [...'MThd'.codeUnits, 9, 9]);
      expect(defaultKaraokeFolder, '/storage/emulated/0/RemoteTunes/DATA');
    } finally {
      SongPack.current = null;
      await dir.delete(recursive: true);
    }
  });

  test('small packs of your own are found by name, joined to the main pack, and read back', () async {
    final dir = await Directory.systemTemp.createTemp('pack_test4');
    try {
      Future<void> make(String sub, String name, Map<String, int> songs) async {
        final src = Directory('${dir.path}/src_$name')..createSync();
        for (final e in songs.entries) {
          File('${src.path}/${e.key}').writeAsBytesSync([...'MThd'.codeUnits, e.value]);
        }
        await buildSongPack(src, Directory('${dir.path}/$sub'), name: name);
      }

      await make('data', 'songs', {'000001 - Main One - A.mid': 1, '000145 - Main Two - B.mid': 2});
      await make('mypacks', 'party', {'200001 - Party One - C.mid': 3, '000145 - Clash - D.mid': 9});
      await make('mypacks/more', 'oldies', {'200002 - Oldie - E.kar': 4});
      File('${dir.path}/mypacks/broken.rtidx').writeAsBytesSync([1, 2, 3]);
      expect(File('${dir.path}/mypacks/party.rtidx').existsSync() && File('${dir.path}/mypacks/party.rtpack').existsSync(), isTrue);

      final problems = <String>[];
      final small = await openPacksIn(Directory('${dir.path}/mypacks'), problems: problems);
      expect(small.map((p) => p.$1).toList(), ['oldies', 'party'], reason: 'in the order of their paths (more/oldies, then party)');
      expect(problems.single, startsWith('broken'));
      final main = await SongPack.open('${dir.path}/data/songs.rtidx');
      final clashes = <String, int>{};
      final all = SongPack.merge([('the song pack', main), ...small], clashes: clashes);
      expect(all.songs.map((s) => s.number).toList()..sort(), [1, 145, 200001, 200002]);
      expect(clashes, {'party': 1}, reason: 'number 145 is the main pack\'s: the party one is left out');
      expect(await all.bytes(145), [...'MThd'.codeUnits, 2]);
      expect(await all.bytes(200001), [...'MThd'.codeUnits, 3]);
      expect(await all.bytes(200002), [...'MThd'.codeUnits, 4]);
      expect(await openPacksIn(Directory('${dir.path}/nothing')), isEmpty);
    } finally {
      await dir.delete(recursive: true);
    }
  });
  test('the pack\'s names can show with capitals, and back as the pack has them; a changed song keeps its own names', () async {
    final pack = SongPack.forTest([
      const PackSong(number: 1, title: 'how do i live without you', artist: 'leann rimes', offset: 0, packed: 0, size: 0),
      const PackSong(number: 2, title: 'dancing queen', artist: 'ABBA', offset: 0, packed: 0, size: 0),
    ]);
    final before = pack.changes;
    await pack.showCapitals(true);
    expect(pack.capitals, isTrue);
    expect(pack.byNumber(1)!.label, 'How Do I Live Without You - Leann Rimes');
    expect(pack.byNumber(2)!.label, 'Dancing Queen - ABBA', reason: 'one word in capitals stays');
    expect(pack.songs.first.title, 'How Do I Live Without You');
    expect(pack.changes, greaterThan(before), reason: 'lists made from the songs are made again');
    // A song the owner changed shows with capitals too, and goes back to the pack's own names.
    pack.useEdited(1, 'x.kar', title: 'my own version', artist: 'me');
    expect(pack.byNumber(1)!.label, 'My Own Version - Me');
    await pack.showCapitals(false);
    expect(pack.byNumber(1)!.label, 'my own version - me');
    pack.useOriginal(1);
    expect(pack.byNumber(1)!.label, 'how do i live without you - leann rimes');
    await pack.showCapitals(true);
    pack.useEdited(2, 'y.kar');
    pack.useOriginal(2);
    await pack.showCapitals(false);
    expect(pack.byNumber(2)!.label, 'dancing queen - ABBA');
  });
}
