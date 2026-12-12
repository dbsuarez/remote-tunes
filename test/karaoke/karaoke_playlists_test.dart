import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_playlists.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late KaraokePlaylists lists;
  var n = 0;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    n = 0;
    lists = KaraokePlaylists(newId: () => 'p${++n}');
  });

  test('a whole playlist goes in as listed, shuffled, or A to Z by title', () {
    const songs = ['/k/c.mid', '/k/a.mid', '/k/b.mid'];
    final titles = {'/k/c.mid': 'charlie', '/k/a.mid': 'Alpha', '/k/b.mid': 'bravo'};
    String titleOf(String p) => titles[p]!;
    expect(inAddOrder(songs, AddOrder.listed, titleOf), songs);
    expect(inAddOrder(songs, AddOrder.az, titleOf), ['/k/a.mid', '/k/b.mid', '/k/c.mid'], reason: 'capitals or not');
    final mixed = inAddOrder(songs, AddOrder.shuffle, titleOf, Random(1));
    expect(mixed.toSet(), songs.toSet());
    expect(songs, ['/k/c.mid', '/k/a.mid', '/k/b.mid'], reason: 'the list itself is left as it was');
  });

  test('a playlist is made with songs in it (once each), renamed, and deleted', () async {
    final l = await lists.create('  Friday night  ', ['/a.kar', '/b.kar', '/a.kar']);
    expect(l!.name, 'Friday night');
    expect(l.songs, ['/a.kar', '/b.kar']);
    await lists.rename('p1', 'Saturday');
    expect(lists.byId('p1')!.name, 'Saturday');
    await lists.rename('p1', '   ');
    expect(lists.byId('p1')!.name, 'Saturday', reason: 'a blank name is refused');
    expect(await lists.create('   '), isNull);
    await lists.delete('p1');
    expect(lists.lists, isEmpty);
  });

  test('songs are added at the end without doubles, removed, and moved', () async {
    await lists.create('One', ['/a', '/b', '/c']);
    expect(await lists.add('p1', ['/c', '/d', '/e']), 2);
    expect(lists.byId('p1')!.songs, ['/a', '/b', '/c', '/d', '/e']);
    expect(await lists.add('p1', ['/a']), 0);
    expect(await lists.add('nope', ['/a']), 0);
    await lists.remove('p1', '/b');
    expect(lists.byId('p1')!.songs, ['/a', '/c', '/d', '/e']);
    // As a drag reports it: the first one dropped after the third.
    await lists.move('p1', 0, 3);
    expect(lists.byId('p1')!.songs, ['/c', '/d', '/a', '/e']);
    await lists.move('p1', 3, 0);
    expect(lists.byId('p1')!.songs, ['/e', '/c', '/d', '/a']);
    await lists.move('p1', 9, 0);
    expect(lists.byId('p1')!.songs.length, 4, reason: 'a move from nowhere changes nothing');
  });

  test('they are kept, and a damaged store gives what can be read', () async {
    await lists.create('Kept', ['/a']);
    await lists.create('Also', ['/b', '/c']);
    final again = KaraokePlaylists();
    await again.load();
    expect(again.lists.map((l) => l.name), ['Kept', 'Also']);
    expect(again.lists.last.songs, ['/b', '/c']);
    SharedPreferences.setMockInitialValues({'karaoke_playlists': '[{"id":"x","name":"Good","songs":["/z",7]},{"id":1},"junk",{"id":"y","name":" ","songs":[]}]'});
    final odd = KaraokePlaylists();
    await odd.load();
    expect(odd.lists.map((l) => l.name), ['Good']);
    expect(odd.lists.single.songs, ['/z']);
    SharedPreferences.setMockInitialValues({'karaoke_playlists': 'not json'});
    final bad = KaraokePlaylists();
    await bad.load();
    expect(bad.lists, isEmpty);
    expect(bad.loaded, isTrue);
  });

  test('there is a limit on how many lists', () async {
    for (var i = 0; i < KaraokePlaylists.mostLists; i++) {
      expect(await lists.create('L$i'), isNotNull);
    }
    expect(await lists.create('one too many'), isNull);
  });
}
