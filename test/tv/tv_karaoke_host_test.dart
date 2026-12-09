import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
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
  List<String> get kinds => [for (final s in sent) s.$1];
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
    expect(base64.decode(link.sent.single.$2['bytes'] as String), utf8.encode('pack:000145'));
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

  test('asks that are not karaoke are left alone', () {
    expect(host.hear(ask('toggle')), isFalse);
    expect(link.sent, isEmpty);
  });
}
