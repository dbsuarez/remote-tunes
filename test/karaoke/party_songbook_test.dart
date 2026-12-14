import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/party_server.dart';
import 'package:remote_tunes/features/karaoke/party_songbook.dart';

void main() {
  final songs = [
    const PartySong(number: 3, title: 'Zebra Song', artist: 'Adam', path: 'p3'),
    const PartySong(number: 1, title: 'Apple', artist: 'Zed', path: 'p1'),
    const PartySong(number: 2, title: 'avocado', artist: 'Bob', path: 'p2'),
    const PartySong(number: 4, title: '(Everything) I Do', artist: 'Bryan', path: 'p4'),
    const PartySong(number: 5, title: '99 Luftballons', artist: 'Nena', path: 'p5'),
  ];

  test('songs are filed by the first letter, case ignored; digits and signs go under #', () {
    final book = PartySongbook(() => songs);
    final a = book.browse(letter: 'A');
    expect([for (final s in a.songs) s.number], [1, 2]);
    expect(a.letters, ['A', 'E', 'Z', '#']);
    expect([for (final s in book.browse(letter: 'E').songs) s.number], [4], reason: 'the opening bracket is skipped');
    expect([for (final s in book.browse(letter: '#').songs) s.number], [5]);
  });

  test('by artist, and the pages', () {
    final book = PartySongbook(() => songs, pageSize: 2);
    final r = book.browse(by: 'artist');
    expect([for (final s in r.songs) s.number], [3, 2], reason: 'Adam, Bob first');
    expect(r.pages, 3);
    expect(r.total, 5);
    expect([for (final s in book.browse(by: 'artist', page: 2).songs) s.number], [1]);
    expect(book.browse(by: 'artist', page: 99).songs.length, 1, reason: 'a page beyond the end is the last one');
  });

  test('the book follows the songs when they change', () {
    var list = songs;
    final book = PartySongbook(() => list);
    expect(book.browse(letter: 'Q').total, 0);
    list = [...songs, const PartySong(number: 9, title: 'Queen', artist: 'X', path: 'p9')];
    expect(book.browse(letter: 'Q').total, 1);
  });

  test('the same songs are sorted once, not at every page (60,000 songs on a TV)', () {
    var keys = 0;
    final big = [for (var i = 0; i < 2000; i++) PartySong(number: i, title: 'T${(i * 7919) % 2000}', artist: 'A', path: 'p$i')];
    final book = PartySongbook(() {
      keys++;
      return big;
    });
    final sw = Stopwatch()..start();
    book.browse();
    final once = sw.elapsedMicroseconds;
    sw.reset();
    for (var i = 0; i < 20; i++) {
      book.browse(page: i);
    }
    expect(keys, 21);
    expect(sw.elapsedMicroseconds, lessThan(once * 5), reason: 'later pages use the sorted list');
    expect(book.browse().songs.first.title, 'T0');
  });
}
