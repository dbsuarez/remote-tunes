import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_shelf.dart';
import 'package:remote_tunes/features/karaoke/pack_capitals.dart';
import 'package:remote_tunes/features/karaoke/party_server.dart' show PartySong;
import 'package:remote_tunes/features/karaoke/song_order.dart';
import 'package:remote_tunes/features/karaoke/song_pack.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  test('the pack\'s names show with capitals unless the setting is off; turned off, the song list changes at once', () async {
    SharedPreferences.setMockInitialValues({});
    final src = Directory('${root.path}/src')..createSync();
    File('${src.path}/000145 - how do i live - leann rimes.kar').writeAsBytesSync(song().bytes);
    await buildSongPack(src, Directory('${root.path}/DATA'));
    await load();
    expect(SongPack.current!.capitals, isTrue, reason: 'on from a fresh install');
    expect(KaraokeShelf.songs().single.title, 'How Do I Live');
    expect(KaraokeShelf.songs().single.artist, 'Leann Rimes');
    await setPackCapitals(false);
    expect(KaraokeShelf.songs().single.title, 'how do i live');
    expect(await packCapitalsOn(), isFalse, reason: 'kept');
    SongPack.current = null;
    await load();
    expect(SongPack.current!.capitals, isFalse, reason: 'the next time the songs are read too');
  });

  test('the names with capitals are made once and kept beside the pack; read from there after, made again when the pack changes or by hand', () async {
    SharedPreferences.setMockInitialValues({});
    final src = Directory('${root.path}/src')..createSync();
    File('${src.path}/000145 - how do i live - leann rimes.kar').writeAsBytesSync(song().bytes);
    await buildSongPack(src, Directory('${root.path}/DATA'));
    await load();
    final kept = File('${root.path}/DATA/$packCapitalsName');
    expect(kept.existsSync(), isTrue, reason: 'made once and kept');
    expect(kept.readAsStringSync(), contains('145\tHow Do I Live\tLeann Rimes'));
    // The next start reads the kept names (not made again): a name changed in the file shows.
    kept.writeAsStringSync(kept.readAsStringSync().replaceFirst('How Do I Live', 'How Do I Live (Kept)'));
    SongPack.current = null;
    await load();
    expect(KaraokeShelf.songs().single.title, 'How Do I Live (Kept)');
    // By hand: made again from the pack.
    await remakePackCapitals();
    expect(KaraokeShelf.songs().single.title, 'How Do I Live');
    expect(kept.readAsStringSync(), isNot(contains('(Kept)')));
    // The pack changes: the kept names are made again.
    kept.writeAsStringSync(kept.readAsStringSync().replaceFirst('How Do I Live', 'How Do I Live (Kept)'));
    File('${src.path}/000146 - total eclipse - bonnie tyler.kar').writeAsBytesSync(song().bytes);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await buildSongPack(src, Directory('${root.path}/DATA'));
    SongPack.current = null;
    await load();
    expect([for (final s in KaraokeShelf.songs()) s.title], ['How Do I Live', 'Total Eclipse']);
  });
  test('the songs are sorted once and the order kept beside the pack; made again when the owner\'s songs or a pack change', () async {
    SharedPreferences.setMockInitialValues({});
    final src = Directory('${root.path}/src')..createSync();
    File('${src.path}/000145 - zebra song - b.kar').writeAsBytesSync(song().bytes);
    File('${src.path}/000146 - apple song - a.kar').writeAsBytesSync(song().bytes);
    await buildSongPack(src, Directory('${root.path}/DATA'));
    var r = await load();
    expect(r.paths, ['pack:000146', 'pack:000145']);
    final kept = File('${root.path}/DATA/$songOrderName');
    expect(kept.existsSync(), isTrue);
    // The next start reads the kept order (not sorted again): an order changed in the file is the one used.
    kept.writeAsStringSync(kept.readAsStringSync().replaceFirst('pack:000146\npack:000145', 'pack:000145\npack:000146'));
    SongPack.current = null;
    r = await load();
    expect(r.paths, ['pack:000145', 'pack:000146']);
    // A song of the owner's own: sorted again.
    Directory('${root.path}/MyKarMid').createSync();
    File('${root.path}/MyKarMid/120130 - Middle Song - Sublime.kar').writeAsBytesSync(song().bytes);
    SongPack.current = null;
    r = await load();
    expect(r.paths.length, 3);
    expect(r.paths.first, 'pack:000146');
    expect(r.paths[1], endsWith('Middle Song - Sublime.kar'));
    expect(r.paths.last, 'pack:000145');
  });
}
