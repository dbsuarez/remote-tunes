import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_shelf.dart';
import 'package:remote_tunes/features/karaoke/party_server.dart' show PartySong;
import 'package:remote_tunes/features/karaoke/song_pack.dart';

import 'karaoke_session_test.dart' show song;

void main() {
  late Directory root;
  setUp(() {
    root = Directory.systemTemp.createTempSync('shelf');
    SongPack.current = null;
    KaraokeShelf.custom = const [];
  });
  tearDown(() {
    try {
      root.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows keeps a file open a moment
    }
  });

  Future<ShelfLoad> load() => loadKaraokeShelf(dataFolder: '${root.path}/DATA', packsFolder: '${root.path}/MyPacks', customFolder: '${root.path}/MyKarMid');

  test('no folders: no songs and no problem', () async {
    final r = await load();
    expect(r.paths, isEmpty);
    expect(r.problem, isNull);
    expect(KaraokeShelf.songs(), isEmpty);
  });

  test('MyKarMid songs are numbered and on the shelf', () async {
    Directory('${root.path}/MyKarMid').createSync();
    File('${root.path}/MyKarMid/120130 - Wrong Way - Sublime.kar').writeAsBytesSync(song().bytes);
    final r = await load();
    expect(r.custom.keys, [120130]);
    expect(KaraokeShelf.songs().single.number, 120130);
    expect(r.paths.single, endsWith('.kar'));
  });

  test('the songs are one list until they change (a TV party asks for them at every page of the song book)', () {
    PackSong p(int n, String t) => PackSong(number: n, title: t, artist: 'A', offset: 0, packed: 0, size: 0);
    final pack = SongPack.forTest([p(1, 'One'), p(2, 'Two')]);
    SongPack.current = pack;
    final first = KaraokeShelf.songs();
    expect(identical(KaraokeShelf.songs(), first), isTrue);
    pack.useEdited(2, 'own.kar', title: 'Deux', artist: 'B');
    final renamed = KaraokeShelf.songs();
    expect(identical(renamed, first), isFalse, reason: 'an edited song has new names');
    expect(renamed[1].title, 'Deux');
    KaraokeShelf.custom = [const PartySong(number: 120130, title: 'Mine', artist: '', path: 'm.kar')];
    expect(KaraokeShelf.songs().length, 3);
    SongPack.current = SongPack.forTest([p(5, 'Five')]);
    expect([for (final s in KaraokeShelf.songs()) s.number], [5, 120130]);
  });
}
