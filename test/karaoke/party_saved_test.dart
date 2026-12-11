import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/party_saved.dart';
import 'package:remote_tunes/features/karaoke/party_server.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _here = [
  PartySong(number: 5, title: 'Waterloo', artist: 'ABBA', path: 'pack:000005'),
  PartySong(number: 6, title: 'Hello', artist: 'Adele', path: 'pack:000006'),
  PartySong(number: 7, title: 'Hello', artist: 'Lionel Richie', path: 'pack:000007'),
  PartySong(number: 8, title: 'Shallow', artist: 'Lady Gaga & Bradley Cooper', path: 'pack:000008'),
];

void main() {
  PartySaved make() => PartySaved(byNumber: (n) => _here.where((s) => s.number == n).firstOrNull, songs: () => _here);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('songs of another host are found by title and artist, never by a number that is another song here', () {
    expect(
      make().numbersOf([
        {'number': 5, 'title': 'Waterloo', 'artist': 'ABBA'},
        {'number': 5, 'title': 'hello', 'artist': 'Lionel Richie'},
        {'title': 'Shallow', 'artist': 'Bradley Cooper, Lady Gaga'},
        {'number': 6, 'title': 'Not here', 'artist': 'Nobody'},
        {'title': 'Hello', 'artist': 'Somebody else'},
      ]),
      [5, 7, 8, 0, 0],
    );
  });

  test('all the songs are only gone through when a number is not right any more', () {
    var asked = 0;
    final s = PartySaved(byNumber: (n) => _here.where((s) => s.number == n).firstOrNull, songs: () {
      asked++;
      return _here;
    });
    s.numbersOf([{'number': 5, 'title': 'Waterloo', 'artist': 'ABBA'}]);
    expect(asked, 0);
    s.numbersOf([{'number': 9, 'title': 'Waterloo', 'artist': 'ABBA'}, {'number': 9, 'title': 'Hello', 'artist': 'Adele'}]);
    expect(asked, 1);
  });

  test('a list is kept on the phone and found again by name, also for a second guest of that name', () async {
    await make().keep('abcdefgh1234', 'Ana', [{'number': 5, 'title': 'Waterloo', 'artist': 'ABBA'}, {'video': 'dQw4w9WgXcQ', 'title': 'A video', 'artist': ''}, {'title': ''}, 'nonsense']);
    final again = make();
    expect((await again.of('ana'))!.songs.map((s) => s['title']), ['Waterloo', 'A video']);
    expect((await again.of('Ana 2'))!.id, 'abcdefgh1234');
    expect(await again.of('Ben'), isNull);
    await again.keep('abcdefgh1234', 'Ana', const []);
    expect(await make().of('Ana'), isNull, reason: 'all taken out');
  });

  test('what is kept has its limits', () async {
    final s = make();
    for (var i = 0; i < 50; i++) {
      await s.keep('guest${1000 + i}', 'G${i}x', [for (var n = 0; n < 400; n++) {'title': 'Song $n', 'artist': 'x' * 500}]);
    }
    expect(await s.of('G0x'), isNull);
    final last = await s.of('G49x');
    expect(last!.songs.length, PartySaved.mostSongs);
    expect((last.songs.first['artist'] as String).length, 200);
    await s.keep('../x', 'Bad', [{'title': 'a'}]);
    expect(await s.of('Bad'), isNull);
  });
}
