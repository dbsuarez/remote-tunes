import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_reservations.dart';
import 'package:remote_tunes/features/karaoke/party_rules.dart';
import 'package:remote_tunes/features/karaoke/party_saved.dart';
import 'package:remote_tunes/features/karaoke/party_server.dart';
import 'package:remote_tunes/features/karaoke/party_suggest.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _songs = [
  PartySong(number: 21, title: 'Waterloo', artist: 'ABBA', path: 'pack:000021'),
  PartySong(number: 22, title: 'Dancing Queen', artist: 'ABBA', path: 'pack:000022'),
];

void main() {
  late PartyServer server;
  late HttpClient client;
  late PartyRules rules;
  var clock = DateTime(2026, 12, 12, 20);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    clock = DateTime(2026, 12, 12, 20);
    rules = PartyRules(reservations: KaraokeReservations());
    server = PartyServer(
      reservations: rules.reservations,
      rules: rules,
      search: (_, __) => const [],
      byNumber: (n) => _songs.where((s) => s.number == n).firstOrNull,
      nowPlaying: () => null,
      addressesOf: () async => ['192.168.1.20'],
      random: Random(1),
      clock: () => clock,
    );
    await server.start(wanted: 0);
    client = HttpClient();
  });
  tearDown(() async {
    client.close(force: true);
    server.dispose();
  });

  Future<(int, Map<String, dynamic>)> call(String path, {Map<String, dynamic>? body}) async {
    final sep = path.contains('?') ? '&' : '?';
    final uri = Uri.parse('http://127.0.0.1:${server.port}/api/$path${sep}r=${server.room}');
    final req = body == null ? await client.getUrl(uri) : await client.postUrl(uri);
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
    }
    final res = await req.close();
    return (res.statusCode, jsonDecode(await res.transform(utf8.decoder).join()) as Map<String, dynamic>);
  }

  Future<String> join(String name) async => (await call('join', body: {'name': name})).$2['token'] as String;

  test('the overview has the stage\'s pages and the address to bring a friend, with its QR code', () async {
    final token = await join('Ana');
    expect((await call('overview?token=nobody')).$1, 401);
    // No party stage open: nothing to show.
    var j = (await call('overview?token=$token')).$2;
    expect(j['sections'], isEmpty);
    expect(j['join'], isNull);

    server.overview = () => [
          (kind: IdleKind.most, page: const IdlePage(heading: 'MOST SUNG', rows: [(n: 21, shown: null, title: 'Waterloo', sub: 'ABBA', end: '×3')])),
          (kind: IdleKind.top, page: const IdlePage(heading: 'TOP SCORES', ranked: true, rows: [(n: 1, shown: null, title: 'Ben', sub: 'Waterloo', end: '98')])),
          (kind: IdleKind.recent, page: const IdlePage(heading: 'RECENTLY PLAYED')),
        ];
    j = (await call('overview?token=$token')).$2;
    final sections = j['sections'] as List;
    expect(sections.map((s) => s['heading']), ['Most sung', 'Top scores'], reason: 'an empty page is left out');
    expect(sections[0]['ranked'], isFalse);
    expect(sections[0]['rows'][0], {'n': 21, 'title': 'Waterloo', 'sub': 'ABBA', 'end': '×3'});
    expect(sections[1]['ranked'], isTrue);
    expect(j['join'], 'http://127.0.0.1:${server.port}/', reason: 'the address this guest opened, which works for a friend beside them');
    expect(j['qr'], startsWith('<svg'));

    rules.idlePages = {...IdleKind.values}..remove(IdleKind.join);
    j = (await call('overview?token=$token')).$2;
    expect(j['join'], isNull, reason: 'the host turned the QR page off');
    expect(j['qr'], isNull);
  });

  test('a QR code is drawn as an SVG with a white border', () {
    final svg = qrSvg('http://192.168.1.20:8080/?r=abc');
    expect(svg, contains('viewBox="0 0 '));
    expect(svg, contains('fill="#fff"'));
    expect(RegExp(r'h1v1h-1z').allMatches(svg).length, greaterThan(100));
  });

  test('a guest sees all the lists kept under their name, the newest first, and which one this phone has', () async {
    final token = await join('Ana');
    await server.saved.keep('older1234567', 'Ana', [{'number': 21, 'title': 'Waterloo', 'artist': 'ABBA'}], now: DateTime(2026, 12, 1));
    await server.saved.keep('newer1234567', 'ana 2', [{'number': 22, 'title': 'Dancing Queen', 'artist': 'ABBA'}], now: DateTime(2026, 12, 10));
    await server.saved.keep('other1234567', 'Ben', [{'number': 22, 'title': 'Dancing Queen', 'artist': 'ABBA'}], now: DateTime(2026, 12, 11));
    expect((await call('savedlists', body: {'token': 'nobody'})).$1, 401);
    final lists = (await call('savedlists', body: {'token': token, 'id': 'newer1234567'})).$2['lists'] as List;
    expect(lists.map((l) => l['id']), ['newer1234567', 'older1234567']);
    expect(lists.map((l) => l['here']), [true, false]);
    expect(lists[1]['songs'][0]['title'], 'Waterloo');
    expect(lists[1]['at'], DateTime(2026, 12, 1).millisecondsSinceEpoch);

    rules.keepSaved = false;
    expect((await call('savedlists', body: {'token': token})).$2['lists'], isEmpty, reason: 'the host keeps no lists');
  });

  test('all the lists of a name, newest first', () async {
    final s = PartySaved(byNumber: (_) => null, onDisk: false);
    await s.keep('aaaaaaaa1', 'Ana', [{'title': 'One'}], now: DateTime(2026, 1, 1));
    await s.keep('bbbbbbbb2', 'Ana 3', [{'title': 'Two'}], now: DateTime(2026, 2, 1));
    await s.keep('cccccccc3', 'Ben', [{'title': 'Three'}], now: DateTime(2026, 3, 1));
    expect((await s.allOf('ana')).map((l) => l.id), ['bbbbbbbb2', 'aaaaaaaa1']);
    expect(await s.allOf('Cy'), isEmpty);
  });

  test('the guest page has the overview\'s extras, the Share button and the lists the host keeps', () async {
    final req = await client.getUrl(Uri.parse('http://127.0.0.1:${server.port}/?r=${server.room}'));
    final page = await (await req.close()).transform(utf8.decoder).join();
    for (final part in ['id="extras"', 'id="invite"', 'id="qr"', 'id="copylink"', 'id="favmore"', 'Share ⋮', 'id="moremenu"', "'savedlists'", "'overview?token='", 'My lists the host keeps']) {
      expect(page, contains(part));
    }
  });

  test('without the party code a guest gets in by the address alone; with it, only with the code', () async {
    expect(rules.askCode, isFalse, reason: 'no code is the default');
    expect(await server.urls(), ['http://192.168.1.20:${server.port}/']);
    final plain = await client.getUrl(Uri.parse('http://127.0.0.1:${server.port}/api/join'));
    expect((await plain.close()).statusCode, isNot(403));
    final token = await join('Ana');
    expect((await call('overview?token=$token')).$1, 200, reason: 'an old link with the code still works');
    rules.askCode = true;
    expect(await server.urls(), ['http://192.168.1.20:${server.port}/?r=${server.room}']);
    final bare = await client.getUrl(Uri.parse('http://127.0.0.1:${server.port}/api/state?token=$token'));
    expect((await bare.close()).statusCode, 403);
  });

  test('a list comes back by itself when it can only be this guest\'s; otherwise the guest is asked', () async {
    await server.saved.keep('anaslist1234', 'Ana', [{'number': 21, 'title': 'Waterloo', 'artist': 'ABBA'}]);
    final ana = await join('Ana');
    var j = (await call('savedfind', body: {'token': ana})).$2;
    expect(j['id'], 'anaslist1234');
    expect(j['sure'], isTrue);
    // A second Ana at the party: it could be hers.
    final ana2 = await join('ana');
    j = (await call('savedfind', body: {'token': ana2})).$2;
    expect(j['sure'], isFalse);
    // Two lists under the name: which one is not known.
    await server.saved.keep('anaslist5678', 'Ana', [{'number': 22, 'title': 'Dancing Queen', 'artist': 'ABBA'}]);
    final ben = await join('Ben');
    await server.saved.keep('benslist1234', 'Ben', [{'number': 22, 'title': 'Dancing Queen', 'artist': 'ABBA'}]);
    await server.saved.keep('benslist5678', 'Ben', [{'number': 21, 'title': 'Waterloo', 'artist': 'ABBA'}]);
    expect((await call('savedfind', body: {'token': ben})).$2['sure'], isFalse);
  });

  test('a guest changes their name: their songs go along, and a name another guest has is free once that page is gone', () async {
    final old = await join('Dante');
    rules.reservations.reserve('pack:000021', by: 'Dante');
    final me = await join('Dante');
    expect((await call('state?token=$me')).$2['me'], 'Dante 2');
    expect((await call('rename', body: {'token': me, 'name': 'dante'})).$1, 409, reason: 'the other Dante was here a moment ago');
    expect((await call('rename', body: {'token': me, 'name': rules.hostName})).$1, 409);
    clock = clock.add(const Duration(minutes: 2));
    await call('state?token=$me');
    final j = (await call('rename', body: {'token': me, 'name': 'Dante'})).$2;
    expect(j['name'], 'Dante');
    expect((await call('state?token=$old')).$1, 401, reason: 'the old page was this guest at another address');
    expect(rules.reservations.singerOf('pack:000021'), 'Dante');
    expect(server.guestCount.value, 1);
    final ben = await join('Ben');
    rules.reservations.reserve('pack:000022', by: 'Ben');
    expect((await call('rename', body: {'token': ben, 'name': 'Benny'})).$2['ok'], isTrue);
    expect(rules.reservations.singerOf('pack:000022'), 'Benny');
    expect((await call('state?token=$ben')).$2['me'], 'Benny');
  });
}
