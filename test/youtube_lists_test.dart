import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/youtube/youtube_browser.dart';
import 'package:remote_tunes/features/youtube/youtube_lists.dart';

void main() {
  final lists = [
    const YtList(name: 'A', videos: ['a1', 'a2', 'a3'], playlist: 'PL1'),
    const YtList(name: 'B', videos: ['b1']),
  ];

  group('changing lists', () {
    test('a video goes in once, and a list that does not exist is made', () {
      expect(withYtVideo(lists, 'B', 'b2')[1].videos, ['b1', 'b2']);
      expect(withYtVideo(lists, 'B', 'b1'), same(lists));
      expect(withYtVideo(lists, 'New', 'x').last.videos, ['x']);
    });

    test('a changed list stops being a copy of the YouTube playlist, an untouched one does not', () {
      expect(withYtVideo(lists, 'A', 'a4').first.playlist, isNull);
      expect(withoutYtVideo(lists, 'A', 0).first.playlist, isNull);
      expect(movedYtVideo(lists, 'A', 0, 2).first.playlist, isNull);
      expect(withYtVideo(lists, 'B', 'b2').first.playlist, 'PL1');
      expect(renamedYtList(lists, 'A', 'Z').first.playlist, 'PL1', reason: 'a new name changes nothing in it');
    });

    test('taking out and moving', () {
      expect(withoutYtVideo(lists, 'A', 1).first.videos, ['a1', 'a3']);
      expect(withoutYtVideo(lists, 'A', 9), lists);
      expect(movedYtVideo(lists, 'A', 0, 2).first.videos, ['a2', 'a3', 'a1']);
      expect(movedYtVideo(lists, 'A', 2, 0).first.videos, ['a3', 'a1', 'a2']);
      expect(movedYtVideo(lists, 'A', 0, 7), lists);
    });

    test('names: taken ones are turned down, free ones are numbered', () {
      expect(renamedYtList(lists, 'A', 'B'), same(lists));
      expect(renamedYtList(lists, 'A', '  ').first.name, 'A');
      expect(renamedYtList(lists, 'A', 'Z').map((l) => l.name), ['Z', 'B']);
      expect(freeYtName(lists, 'A'), 'A (2)');
      expect(freeYtName(lists, 'C'), 'C');
      expect(freeYtName(lists, ' '), 'New list');
      expect(withoutYtList(lists, 'A').map((l) => l.name), ['B']);
    });
  });

  group('a page of the site', () {
    test('a playlist, a channel, and something that is neither', () {
      const playlist = YtPage(url: 'https://m.youtube.com/playlist?list=PLx', canonical: 'https://www.youtube.com/playlist?list=PLx', title: 'Mix - YouTube');
      expect(playlist.playlistId, 'PLx');
      expect(playlist.name, 'Mix');
      expect(playlist.savable, isTrue);

      const channel = YtPage(url: 'https://m.youtube.com/@band', channel: 'UCabcdefghijklmnopqrstuv', title: 'Band - YouTube');
      expect(channel.uploadsId, 'UUabcdefghijklmnopqrstuv');
      expect(channel.playlistId, isNull);

      const results = YtPage(url: 'https://m.youtube.com/results?search_query=x', canonical: 'https://www.youtube.com/results?search_query=x');
      expect(results.savable, isFalse);
      expect(const YtPage(url: 'https://m.youtube.com/@band', channel: 'nonsense').savable, isFalse);
    });
  });
}
