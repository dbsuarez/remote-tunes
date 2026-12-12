import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_playlist_file.dart';
import 'package:remote_tunes/features/karaoke/karaoke_playlists.dart';
import 'package:remote_tunes/features/karaoke/party_saved.dart';
import 'package:remote_tunes/features/karaoke/song_pack.dart';
import 'package:shared_preferences/shared_preferences.dart';

SongName _names(String path) => switch (path) {
      'pack:000005' => (title: 'Waterloo', artist: 'ABBA'),
      'pack:000006' => (title: 'Hello', artist: 'Adele'),
      _ => (title: path.split('/').last.replaceAll('.kar', ''), artist: ''),
    };

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('playlists go to a file with the names of their songs, and come back from it', () {
    final bytes = exportKaraokePlaylists([
      const KaraokePlaylist(id: 'a', name: 'Party', songs: ['pack:000005', '/sdcard/RemoteTunes/MyKarMid/Mine.kar']),
    ], _names);
    final read = readKaraokePlaylists(bytes)!;
    expect(read.single.name, 'Party');
    expect(read.single.songs.map((s) => (s.path, s.title, s.artist)), [
      ('pack:000005', 'Waterloo', 'ABBA'),
      ('/sdcard/RemoteTunes/MyKarMid/Mine.kar', 'Mine', ''),
    ]);
    expect(readKaraokePlaylists(Uint8List.fromList(utf8.encode('{"kind":"something else","lists":[]}'))), isNull);
    expect(readKaraokePlaylists(Uint8List.fromList([1, 2, 3])), isNull);
  });

  test('songs are found on the other phone by number, by file, or by title and artist', () {
    final pack = SongPack.forTest(const [
      PackSong(number: 5, title: 'Waterloo', artist: 'ABBA', offset: 0, packed: 0, size: 0),
      PackSong(number: 7, title: 'Hello', artist: 'Adele', offset: 0, packed: 0, size: 0),
      PackSong(number: 8, title: 'Hello', artist: 'Lionel Richie', offset: 0, packed: 0, size: 0),
    ]);
    final finder = SongFinder(
      pack: pack,
      files: const ['/other/place/Mine.kar'],
      nameOf: (p) => p.startsWith('pack:') ? (title: pack.byPath(p)!.title, artist: pack.byPath(p)!.artist) : _names(p),
      exists: (_) => false,
    );
    expect(finder.find((path: 'pack:000005', title: 'Waterloo', artist: 'ABBA')), 'pack:000005');
    expect(finder.find((path: 'pack:000006', title: 'Hello', artist: 'Lionel Richie')), 'pack:000008', reason: 'number 6 is not here: found by name');
    expect(finder.find((path: 'pack:000005', title: 'Hello', artist: 'Adele')), 'pack:000007', reason: 'number 5 is another song here');
    expect(finder.find((path: '/sdcard/MyKarMid/Mine.kar', title: 'Mine', artist: '')), '/other/place/Mine.kar', reason: 'the same file in another folder');
    expect(finder.find((path: 'pack:000009', title: 'Not Here', artist: 'Nobody')), isNull);
  });

  test('importing adds new playlists, leaves out one that is here already, and numbers a name that is taken', () async {
    final lists = KaraokePlaylists();
    await lists.load();
    await lists.create('Party', ['pack:000005']);
    final pack = SongPack.forTest(const [
      PackSong(number: 5, title: 'Waterloo', artist: 'ABBA', offset: 0, packed: 0, size: 0),
      PackSong(number: 6, title: 'Hello', artist: 'Adele', offset: 0, packed: 0, size: 0),
    ]);
    final finder = SongFinder(pack: pack, files: const [], nameOf: _names, exists: (_) => false);
    final r = await importKaraokePlaylists(lists, [
      (name: 'Party', songs: [(path: 'pack:000005', title: 'Waterloo', artist: 'ABBA')]),
      (name: 'party', songs: [(path: 'pack:000006', title: 'Hello', artist: 'Adele'), (path: '/gone.kar', title: '', artist: '')]),
      (name: 'Nothing', songs: [(path: '/gone.kar', title: '', artist: '')]),
    ], finder);
    expect((r.lists, r.songs, r.missing), (1, 1, 2));
    expect(lists.lists.map((l) => l.name), ['Party', 'party 2']);
    expect(lists.lists.last.songs, ['pack:000006']);
  });

  test('the guests\' saved songs go in the file too, and the other phone keeps the newer of each', () async {
    final bytes = exportKaraokePlaylists(const [], _names, guests: [
      (id: 'anaslist1234', name: 'Ana', at: 200, songs: [{'number': 5, 'title': 'Waterloo', 'artist': 'ABBA'}]),
      (id: 'benslist1234', name: 'Ben', at: 100, songs: [{'title': 'Hello', 'artist': 'Adele'}]),
    ]);
    expect(readKaraokePlaylists(bytes), isEmpty);
    final read = readGuestLists(bytes);
    expect(read.map((g) => g.name), ['Ana', 'Ben']);
    expect(readGuestLists(exportKaraokePlaylists(const [], _names)), isEmpty);

    final saved = PartySaved(byNumber: (_) => null, onDisk: false);
    await saved.keep('benslist1234', 'Ben', [{'title': 'Newer here'}], now: DateTime.fromMillisecondsSinceEpoch(500));
    expect(await saved.addAll(read), 1, reason: 'Ben\'s list here is newer');
    expect((await saved.of('ana'))!.songs.single['title'], 'Waterloo');
    expect((await saved.of('Ben'))!.songs.single['title'], 'Newer here');
    expect(await saved.addAll(read), 0, reason: 'taken already');
  });

  test('no more guests\' lists are kept than the most, the oldest go first', () async {
    final saved = PartySaved(byNumber: (_) => null, onDisk: false);
    await saved.addAll([for (var i = 0; i < PartySaved.mostLists + 5; i++) (id: 'guest${1000 + i}', name: 'G$i', at: i, songs: [{'title': 'Song'}])]);
    expect((await saved.all()).length, PartySaved.mostLists);
    expect(await saved.of('G0'), isNull);
    expect(await saved.of('G${PartySaved.mostLists + 4}'), isNotNull);
  });
}
