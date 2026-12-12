import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/machine_numbers.dart';
import 'package:remote_tunes/features/karaoke/party_server.dart';
import 'package:remote_tunes/features/tv/cast_ports.dart';
import 'package:remote_tunes/features/tv/tv_karaoke_host.dart';
import 'package:remote_tunes/features/tv/tv_protocol.dart';

class _Link implements CastLink {
  final sent = <(String, Map<String, Object?>)>[];
  @override
  String get tv => 'TV';
  @override
  Stream<Map<String, Object?>> get messages => const Stream.empty();
  @override
  Stream<bool> get back => const Stream.empty();
  @override
  Future<void> get lost => Completer<void>().future;
  @override
  bool get isLost => false;
  @override
  void send(String kind, [Map<String, Object?> data = const {}]) => sent.add((kind, data));
  @override
  Future<void> release() async {}
  /// What was sent, without the news of the waiting list.
  List<String> get kinds => [for (final s in sent) if (s.$1 != TvTo.kqueue) s.$1];
}

Map<String, Object?> ask(String what, [Map<String, Object?> more = const {}]) => {'t': TvFrom.ask, 'what': what, ...more};

void main() {
  late _Link link;
  late TvKaraokeHost host;
  var paused = 0;
  final songs = [
    const PartySong(number: 145, title: 'Bohemian Rhapsody', artist: 'Queen', path: 'pack:000145'),
    const PartySong(number: 7, title: 'Imagine', artist: 'John Lennon', path: 'pack:000007'),
    const PartySong(number: 1450, title: 'Another One Bites the Dust', artist: 'Queen', path: 'pack:001450'),
  ];

  setUp(() {
    link = _Link();
    paused = 0;
    host = TvKaraokeHost(link: link, songs: () => songs, readBytes: (p) async => Uint8List.fromList(utf8.encode(p)), pauseMusic: () async => paused++, pageSize: 2);
  });

  List<Object?> cards() => (link.sent.last.$2['cards'] as List).map((c) => (c as Map)['t']).toList();

  test('the list is sorted by title and comes a page at a time', () {
    expect(host.hear(ask('klist', {'q': '', 'offset': 0})), isTrue);
    expect(link.sent.last.$1, TvTo.list);
    expect(link.sent.last.$2['kind'], 'karaoke');
    expect(link.sent.last.$2['total'], 3);
    expect(cards(), ['Another One Bites the Dust', 'Bohemian Rhapsody']);
    host.hear(ask('klist', {'q': '', 'offset': 2}));
    expect(cards(), ['Imagine']);
  });

  test('a number finds the songs whose number starts so; words find title or singer', () {
    host.hear(ask('klist', {'q': '145'}));
    expect(cards(), ['Another One Bites the Dust', 'Bohemian Rhapsody']);
    host.hear(ask('klist', {'q': '000007'}));
    expect(cards(), ['Imagine']);
    host.hear(ask('klist', {'q': 'queen rhap'}));
    expect(cards(), ['Bohemian Rhapsody']);
    host.hear(ask('klist', {'q': 'nothing like it'}));
    expect(link.sent.last.$2['total'], 0);
  });

  test('sing now: the phone music pauses, the file goes to the TV, play follows once it is loaded', () async {
    host.hear(ask('kplay', {'id': '145'}));
    await Future<void>.delayed(Duration.zero);
    expect(paused, 1);
    expect(link.kinds, [TvTo.load]);
    expect(base64.decode(link.sent.firstWhere((s) => s.$1 == TvTo.load).$2['bytes'] as String), utf8.encode('pack:000145'));
    host.hear({'t': TvFrom.loaded});
    await Future<void>.delayed(Duration.zero);
    expect(link.kinds, [TvTo.load, TvTo.play]);
    expect(host.now?.number, 145);
  });

  test('a reserved song waits; when the one on the TV is done the next is sent', () async {
    host.hear(ask('kplay', {'id': '145'}));
    await Future<void>.delayed(Duration.zero);
    host.hear({'t': TvFrom.loaded});
    await Future<void>.delayed(Duration.zero);
    host.hear(ask('kreserve', {'id': '7'}));
    expect(host.waiting.map((s) => s.number), [7]);
    host.hear({'t': TvFrom.state, 'done': false, 'playing': true});
    host.hear({'t': TvFrom.state, 'done': true});
    await Future<void>.delayed(Duration.zero);
    expect(host.waiting, isEmpty);
    expect(link.kinds.last, TvTo.load);
    expect(host.now?.number, 7);
  });

  test('a done that comes before the song was started belongs to the song before', () async {
    host.hear(ask('kplay', {'id': '145'}));
    await Future<void>.delayed(Duration.zero);
    host.hear(ask('kreserve', {'id': '7'}));
    host.hear({'t': TvFrom.state, 'done': true});
    await Future<void>.delayed(Duration.zero);
    expect(host.now?.number, 145, reason: 'not loaded yet: nothing moved on');
    expect(host.waiting.length, 1);
  });

  test('reserving with nothing playing sings at once; kstop clears the list', () async {
    host.hear(ask('kreserve', {'id': '7'}));
    await Future<void>.delayed(Duration.zero);
    expect(link.kinds, [TvTo.load]);
    host.hear(ask('kreserve', {'id': '145'}));
    expect(host.waiting.length, 1);
    host.hear(ask('kstop'));
    expect(host.waiting, isEmpty);
    expect(host.now, isNull);
  });

  test('the TV is told what is singing and what waits, each time it changes', () async {
    Map<String, Object?> last() => link.sent.lastWhere((s) => s.$1 == TvTo.kqueue).$2;
    host.hear(ask('kplay', {'id': '145'}));
    await Future<void>.delayed(Duration.zero);
    host.hear({'t': TvFrom.loaded});
    await Future<void>.delayed(Duration.zero);
    expect(last()['now'], '000145  –  Bohemian Rhapsody  –  Queen');
    expect(last()['next'], isEmpty);
    host.hear(ask('kreserve', {'id': '7'}));
    expect(last()['next'], ['000007  –  Imagine  –  John Lennon']);
    host.hear({'t': TvFrom.state, 'done': false, 'playing': true});
    host.hear({'t': TvFrom.state, 'done': true});
    await Future<void>.delayed(Duration.zero);
    expect(last()['now'], '000007  –  Imagine  –  John Lennon');
    expect(last()['next'], isEmpty);
    host.hear(ask('kstop'));
    expect(last()['now'], isNull);
  });

  group('Reyna numbers', () {
    // Reyna 3416 is our 145; Reyna 52 is our 7; our 1450 has no Reyna number.
    setUp(() => MachineNumbers.current = MachineNumbers.parse('name,Reyna\n3416,145\n52,7\n'));
    tearDown(() => MachineNumbers.current = null);
    TvKaraokeHost reyna({bool on = true}) => TvKaraokeHost(link: link, songs: () => songs, readBytes: (p) async => Uint8List.fromList(utf8.encode(p)), pauseMusic: () async => paused++, machine: on);
    List<Object?> subs() => (link.sent.last.$2['cards'] as List).map((c) => (c as Map)['sub']).toList();

    test('on: a number finds by the Reyna number, and the cards show it', () {
      final h = reyna();
      h.hear(ask('klist', {'q': '34'}));
      expect(cards(), ['Bohemian Rhapsody']);
      expect(subs(), ['3416  –  Queen']);
      h.hear(ask('klist', {'q': ''}));
      expect(subs(), ['—  –  Queen', '3416  –  Queen', '52  –  John Lennon']);
    });

    test('on: a number typed on the TV is a Reyna number; a tapped card is still ours', () async {
      final h = reyna();
      h.hear(ask('kreserve', {'id': '3416', 'typed': true}));
      await Future<void>.delayed(Duration.zero);
      expect(h.now?.number, 145);
      h.hear(ask('kreserve', {'id': '7'}));
      expect(h.waiting.map((s) => s.number), [7]);
      h.hear(ask('kreserve', {'id': '145', 'typed': true}));
      expect(h.waiting.length, 1, reason: 'no Reyna 145');
    });

    test('off: our numbers, even with a numbers file loaded', () async {
      final h = reyna(on: false);
      h.hear(ask('klist', {'q': '34'}));
      expect(link.sent.last.$2['total'], 0);
      h.hear(ask('kreserve', {'id': '145', 'typed': true}));
      await Future<void>.delayed(Duration.zero);
      expect(h.now?.number, 145);
    });
  });

  test('asks that are not karaoke are left alone', () {
    expect(host.hear(ask('toggle')), isFalse);
    expect(link.sent, isEmpty);
  });

  group('the background video', () {
    var settings = (use: true, send: false);
    final videos = ['/bgv/a.mp4', '/bgv/b.mp4'];

    TvKaraokeHost withVideos() => TvKaraokeHost(
          link: link,
          songs: () => songs,
          readBytes: (p) async => Uint8List(3),
          videos: () => videos,
          bgvAt: (p) => {'path': '/cast/bgv/${videos.indexOf(p)}', 'port': 9, 'key': 'k'},
          bgvSettings: () async => settings,
          random: Random(1),
        );

    Future<void> sing(TvKaraokeHost h, String id) async {
      h.hear(ask('kplay', {'id': id}));
      await Future<void>.delayed(const Duration(milliseconds: 30)); // the size of the video is read from the disk
      h.hear({'t': TvFrom.loaded});
      await Future<void>.delayed(Duration.zero);
    }

    test('each song is told a video first (streamed by default), a different one each time', () async {
      settings = (use: true, send: false);
      final h = withVideos();
      await sing(h, '145');
      expect(link.kinds.take(2), [TvTo.bgv, TvTo.load]);
      final first = link.sent.first.$2;
      expect(first['send'], false);
      expect(first['name'], anyOf('a.mp4', 'b.mp4'));
      expect(first['port'], 9);
      h.hear({'t': TvFrom.state, 'done': true});
      h.hear(ask('kplay', {'id': '7'}));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final bgvs = link.sent.where((s) => s.$1 == TvTo.bgv).toList();
      expect(bgvs.length, 2);
      expect(bgvs[1].$2['path'], isNot(bgvs[0].$2['path']));
    });

    test('send: the TV is told to keep a copy', () async {
      settings = (use: true, send: true);
      await sing(withVideos(), '145');
      expect(link.sent.first.$2['send'], true);
    });

    test('off, or no video: the TV is told to use its own background', () async {
      settings = (use: false, send: false);
      await sing(withVideos(), '145');
      expect(link.sent.first.$1, TvTo.bgv);
      expect(link.sent.first.$2['path'], isNull);
      link.sent.clear();
      settings = (use: true, send: false);
      videos.clear();
      await sing(withVideos(), '7');
      expect(link.sent.first.$2['path'], isNull);
      videos.addAll(['/bgv/a.mp4', '/bgv/b.mp4']);
    });
  });
}
