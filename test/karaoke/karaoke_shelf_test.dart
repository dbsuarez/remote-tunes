import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_shelf.dart';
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
}
