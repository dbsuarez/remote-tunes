import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_reservations.dart';
import 'package:remote_tunes/features/karaoke/party_server.dart';

const _songs = [
  PartySong(number: 1, title: 'Boom Boom', artist: 'Venga Boys', path: 'pack:000001'),
  PartySong(number: 20, title: 'Hark the Herald', artist: 'Christmas Song', path: 'pack:000020'),
  PartySong(number: 21, title: 'Waterloo', artist: 'ABBA', path: 'pack:000021'),
  PartySong(number: 22, title: 'Dancing Queen', artist: 'ABBA', path: 'pack:000022'),
  PartySong(number: 23, title: 'Fernando', artist: 'ABBA', path: 'pack:000023'),
];

void main() {
  late KaraokeReservations res;
  late PartyServer server;
  late HttpClient client;
  String? now;

  setUp(() async {
    res = KaraokeReservations();
    now = null;
    server = PartyServer(
      reservations: res,
      search: (words, limit) {
        final w = words.toLowerCase().split(' ').where((x) => x.isNotEmpty).toList();
        return _songs.where((s) => w.every((x) => '${s.title} ${s.artist} ${s.number}'.toLowerCase().contains(x))).take(limit).toList();
      },
      byNumber: (n) => _songs.where((s) => s.number == n).firstOrNull,
      nowPlaying: () => now,
      addressesOf: () async => ['192.168.1.20'],
      random: Random(1),
    );
    await server.start(wanted: 0);
    client = HttpClient();
  });
  tearDown(() async {
    client.close(force: true);
    server.dispose();
  });

  Future<(int, Map<String, dynamic>)> call(String path, {Map<String, dynamic>? body, String? room}) async {
    final sep = path.contains('?') ? '&' : '?';
    final uri = Uri.parse('http://127.0.0.1:${server.port}/api/$path${sep}r=${room ?? server.room}');
    final req = body == null ? await client.getUrl(uri) : await client.postUrl(uri);
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
    }
    final res = await req.close();
    final text = await res.transform(utf8.decoder).join();
    return (res.statusCode, jsonDecode(text) as Map<String, dynamic>);
  }

  Future<String> join(String name) async => (await call('join', body: {'name': name})).$2['token'] as String;

  test('the page is served, and the address carries the room code', () async {
    final req = await client.getUrl(Uri.parse('http://127.0.0.1:${server.port}/'));
    final res = await req.close();
    expect(res.statusCode, 200);
    expect(await res.transform(utf8.decoder).join(), contains('Your name'));
    expect(server.room, matches(RegExp(r'^[A-Z]{3}-\d{4}$')));
    expect(await server.urls(), ['http://192.168.1.20:${server.port}/?r=${server.room}']);
  });

  test('a request with the wrong room code is turned away', () async {
    final (status, body) = await call('songs?q=boom', room: 'XXX-0000');
    expect(status, 403);
    expect(body['error'], contains('Wrong room'));
  });

  test('guests join with a name (the same name twice gets a number) and are counted', () async {
    expect((await call('join', body: {'name': '  '})).$1, 400);
    final a = (await call('join', body: {'name': 'Ana'})).$2;
    final b = (await call('join', body: {'name': 'ana'})).$2;
    expect(a['name'], 'Ana');
    expect(b['name'], 'ana 2');
    expect(server.guestCount.value, 2);
  });

  test('songs are searched by words in the title, the artist or the number', () async {
    expect(((await call('songs?q=abba')).$2['songs'] as List).length, 3);
    expect(((await call('songs?q=boom+boom')).$2['songs'] as List).single['number'], 1);
    expect(((await call('songs?q=20')).$2['songs'] as List).single['title'], 'Hark the Herald');
  });

  test('a guest reserves a song: it joins the list with their name; twice is refused, and the limit holds', () async {
    final ana = await join('Ana');
    final ben = await join('Ben');
    final first = await call('reserve', body: {'token': ana, 'number': 21});
    expect(first.$2, {'ok': true, 'title': 'Waterloo', 'position': 1});
    expect(res.items, ['pack:000021']);
    expect(res.singerOf('pack:000021'), 'Ana');
    expect((await call('reserve', body: {'token': ben, 'number': 21})).$1, 409, reason: 'already reserved');
    expect((await call('reserve', body: {'token': ana, 'number': 99})).$1, 404);
    expect((await call('reserve', body: {'token': 'nope', 'number': 22})).$1, 401);
    await call('reserve', body: {'token': ana, 'number': 22});
    await call('reserve', body: {'token': ana, 'number': 23});
    final over = await call('reserve', body: {'token': ana, 'number': 1});
    expect(over.$1, 409);
    expect(over.$2['error'], contains('3 songs waiting'));
    expect((await call('reserve', body: {'token': ben, 'number': 1})).$1, 200, reason: 'Ben has none waiting');
  });

  test('the state shows what is singing now, the list, and which songs are the guest\'s own', () async {
    final ana = await join('Ana');
    final ben = await join('Ben');
    await call('reserve', body: {'token': ana, 'number': 21});
    await call('reserve', body: {'token': ben, 'number': 22});
    var state = (await call('state?token=$ana')).$2;
    expect(state['now'], isNull);
    expect((state['queue'] as List).map((e) => (e['title'], e['singer'], e['mine'])), [('Waterloo', 'Ana', true), ('Dancing Queen', 'Ben', false)]);
    // The host starts Ana's song.
    now = res.takeNext();
    state = (await call('state?token=$ben')).$2;
    expect(state['now'], {'title': 'Waterloo', 'singer': 'Ana'});
    expect((state['queue'] as List).length, 1);
    // A song started by hand does not borrow the last singer's name.
    now = 'pack:000001';
    state = (await call('state?token=$ben')).$2;
    expect(state['now'], {'title': 'Boom Boom', 'singer': null});
    expect((await call('state?token=nope')).$1, 401);
  });

  test('a guest can take their own song out, and only their own', () async {
    final ana = await join('Ana');
    final ben = await join('Ben');
    await call('reserve', body: {'token': ana, 'number': 21});
    expect((await call('remove', body: {'token': ben, 'number': 21})).$1, 403);
    expect(res.items, ['pack:000021']);
    expect((await call('remove', body: {'token': ana, 'number': 21})).$1, 200);
    expect(res.isEmpty, isTrue);
  });

  test('stopping ends the party: nobody is counted any more', () async {
    await join('Ana');
    await server.stop();
    expect(server.running, isFalse);
    expect(server.guestCount.value, 0);
  });
}
