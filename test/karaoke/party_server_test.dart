import 'dart:typed_data';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:remote_tunes/features/karaoke/party_youtube.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:remote_tunes/features/karaoke/karaoke_playlist_file.dart';
import 'package:remote_tunes/features/karaoke/karaoke_playlists.dart';
import 'package:remote_tunes/features/karaoke/karaoke_reservations.dart';
import 'package:remote_tunes/features/karaoke/duet.dart' show DuetTurns;
import 'package:remote_tunes/features/karaoke/machine_numbers.dart';
import 'package:remote_tunes/features/karaoke/party_rules.dart';
import 'package:remote_tunes/features/karaoke/party_mp3s.dart';
import 'package:remote_tunes/features/karaoke/party_server.dart';
import 'package:remote_tunes/features/karaoke/party_songbook.dart';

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
      songbook: PartySongbook(() => _songs, pageSize: 2),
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

  test('the songbook gives a page of songs by title or artist, a letter at a time', () async {
    final (code, all) = await call('browse?by=title&letter=&page=0');
    expect(code, 200);
    expect((all['songs'] as List).length, 2, reason: 'a page is cut at the page size');
    expect(all['pages'], greaterThanOrEqualTo(1));
    expect(all['letters'], isNotEmpty);
    final first = (all['letters'] as List).first as String;
    final (_, one) = await call('browse?by=title&letter=${Uri.encodeQueryComponent(first)}&page=0');
    expect(one['total'], greaterThan(0));
    final req = await client.getUrl(Uri.parse('http://127.0.0.1:${server.port}/?r=${server.room}'));
    final page = await (await req.close()).transform(utf8.decoder).join();
    expect(page, contains('id="tab-book"'));
    expect(page, contains('browse?by='));
  });

  test('the guest page answers a tap where it is seen: a toast at the bottom and a button that says what happened', () async {
    final req = await client.getUrl(Uri.parse('http://127.0.0.1:${server.port}/?r=${server.room}'));
    final page = await (await req.close()).transform(utf8.decoder).join();
    expect(page, contains('id="toast"'));
    expect(page, contains('position:fixed'));
    expect(page, contains('Reserving…'));
    expect(page, contains('Your songs waiting: '), reason: 'the limit is always in view');
    expect(page, contains("'✓'"));
    expect(page, contains("say(j.error || 'Could not reserve.')"));
  });

  test('the guest page goes under the name of the party', () async {
    final rules = PartyRules(reservations: KaraokeReservations())..partyName = 'Ana <3 & Ben';
    final s = PartyServer(reservations: rules.reservations, rules: rules, search: (_, __) => const [], byNumber: (_) => null, nowPlaying: () => null, addressesOf: () async => const []);
    await s.start(wanted: 0);
    addTearDown(s.stop);
    final page = await (await (await client.getUrl(Uri.parse('http://127.0.0.1:${s.port}/'))).close()).transform(utf8.decoder).join();
    expect(page, contains('<title>Ana &lt;3 &amp; Ben</title>'));
    expect(page, contains('id="party">Ana &lt;3 &amp; Ben</h1>'));
  });

  group('the app closes and opens again', () {
    PartyServer make(int seed) => PartyServer(
          reservations: KaraokeReservations(),
          search: (_, __) => const [],
          byNumber: (_) => null,
          nowPlaying: () => null,
          addressesOf: () async => const [],
          random: Random(seed),
          remember: true,
        );

    Future<Map<String, dynamic>> ask(PartyServer s, String path, {String? room, Object? body, int? port}) async {
      final uri = Uri.parse('http://127.0.0.1:${port ?? s.port}/api/$path${path.contains('?') ? '&' : '?'}r=${room ?? s.room}');
      final req = body == null ? await client.getUrl(uri) : await client.postUrl(uri);
      req.persistentConnection = false;
      if (body != null) req.write(jsonEncode(body));
      return jsonDecode(await (await req.close()).transform(utf8.decoder).join()) as Map<String, dynamic>;
    }

    test('the code and the guests stay, so nobody scans again; ending the party forgets them', () async {
      SharedPreferences.setMockInitialValues({});
      final a = make(5);
      await a.start(wanted: 0);
      final token = (await ask(a, 'join', body: {'name': 'Ana'}))['token'];
      await Future<void>.delayed(Duration.zero);
      final room = a.room, port = a.port;
      a.dispose();

      final b = make(6);
      await b.resume();
      expect(b.running, isTrue);
      expect(b.room, room);
      expect(b.port, isNot(port), reason: 'the usual port again (the old one was only taken by chance)');
      expect(b.guestCount.value, 1);
      expect((await ask(b, 'state?token=$token')).containsKey('error'), isFalse);
      expect((await ask(b, 'state?token=$token', port: port)).containsKey('error'), isFalse, reason: 'the pages still open on the old port reach it too');
      await b.stop();
      b.dispose();
      await expectLater(ask(b, 'state?token=$token', port: port), throwsA(isA<SocketException>()), reason: 'ended: the old port is closed too');

      final c = make(7);
      await c.resume(wanted: 0);
      expect(c.running, isFalse);
      await c.start(wanted: 0);
      expect(c.room, isNot(room));
      c.dispose();
    });

    test('an old party is not taken up again, and an old code is told so', () async {
      SharedPreferences.setMockInitialValues({
        'guests_session': jsonEncode({'room': 'OLD-1234', 'key': 'k', 'guests': {}, 'at': DateTime.now().subtract(const Duration(hours: 13)).millisecondsSinceEpoch}),
      });
      final s = make(5);
      await s.resume(wanted: 0);
      expect(s.running, isFalse);
      await s.start(wanted: 0);
      final old = await ask(s, 'songs?q=a', room: 'OLD-1234');
      expect(old['gone'], isTrue);
      expect(old['error'], contains('new code'));
      s.dispose();
    });
  });

  test('guests add YouTube songs: by a link, by the host\'s key, or one kept from before', () async {
    SharedPreferences.setMockInitialValues({
      'rt.youtube.key': 'k',
      'rt.youtube.lists': jsonEncode({'lists': [{'name': ytPartyList, 'videos': ['aaaaaaaaaaa']}]}),
      'rt.youtube.titles': jsonEncode({'aaaaaaaaaaa': ['Old Song (Karaoke)', 'Sing']}),
    });
    var searches = 0;
    final yt = PartyYoutube(
      bundled: () async => null,
      client: MockClient((r) async {
        if (r.url.host == 'www.googleapis.com') {
          searches++;
          return http.Response(jsonEncode({'items': [{'id': {'videoId': 'bbbbbbbbbbb'}, 'snippet': {'title': 'Found', 'channelTitle': 'Sing'}}]}), 200);
        }
        return http.Response(jsonEncode({'title': 'Linked', 'author_name': 'Sing'}), 200);
      }),
    );
    await yt.load();
    final (_, me) = await call('join', body: {'name': 'Ana'});
    final token = me['token'];
    expect((await call('state?token=$token')).$2['youtube'], isNull, reason: 'the stage is not open');
    expect((await call('state?token=$token')).$2['ready'], isNull);
    server.readyCall = 'Ana';
    expect((await call('state?token=$token')).$2['ready'], isTrue, reason: 'Ana is called to get ready');
    server.readyCall = 'Ben';
    expect((await call('state?token=$token')).$2['ready'], isNull, reason: 'someone else is called');
    server.readyCall = null;
    server.youtube = yt;
    expect((await call('state?token=$token')).$2['youtube'], {'search': true});
    expect((await call('yt?q=old')).$2['songs'], [{'video': 'aaaaaaaaaaa', 'title': 'Old Song (Karaoke)', 'artist': 'Sing'}]);
    expect((await call('ytfind', body: {'token': 'nobody', 'q': 'x'})).$1, 401);
    expect(((await call('ytfind', body: {'token': token, 'q': 'found'})).$2['songs'] as List).single['video'], 'bbbbbbbbbbb');
    expect((await call('ytfind', body: {'token': token, 'q': 'found'})).$1, 429, reason: 'not all at once');
    expect((await yt.find('Found')).length, 1);
    expect(searches, 1, reason: 'the same words again do not use up another search');
    await Future<void>.delayed(const Duration(milliseconds: 1600));
    final (_, linked) = await call('ytlink', body: {'token': token, 'url': 'look: https://www.youtube.com/watch?list=RD1&v=ccccccccccc'});
    expect((linked['songs'] as List).single['title'], 'Linked');
    expect((await call('reserve', body: {'token': token, 'video': 'ccccccccccc'})).$2['title'], 'Linked');
    expect((await call('reserve', body: {'token': token, 'video': 'zzzzzzzzzzz'})).$1, 404, reason: 'never looked up');
    expect(res.items, ['yt:ccccccccccc']);
    expect(((await call('state?token=$token')).$2['queue'] as List).single['video'], 'ccccccccccc');
    expect((await call('remove', body: {'token': token, 'video': 'ccccccccccc'})).$2['ok'], isTrue);
    expect(res.isEmpty, isTrue);
  });

  test('links to videos are known however they are copied', () {
    for (final l in ['https://youtu.be/dQw4w9WgXcQ?si=abc', 'https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=RDx', 'https://m.youtube.com/watch?app=desktop&v=dQw4w9WgXcQ', 'https://youtube.com/shorts/dQw4w9WgXcQ']) {
      expect(PartyYoutube.videoIn(l), 'dQw4w9WgXcQ', reason: l);
    }
    expect(PartyYoutube.videoIn('https://example.com/watch?v=dQw4w9WgXcQ'), isNull);
    expect(PartyYoutube.videoIn('waterloo'), isNull);
  });

  Future<String> join(String name) async => (await call('join', body: {'name': name})).$2['token'] as String;

  test('the MP3s tab is paged: 50 a page, by title; a page past the end shows the last', () async {
    server.mp3 = PartyMp3Play(
      list: () => PartyMp3s([
        for (var i = 0; i < 120; i++) PartySong(number: 0, title: 'Song ${(i + 1).toString().padLeft(3, '0')}', artist: i < 60 ? 'Ana' : 'Ben', path: '/m/MP3s/$i.mp3'),
      ]),
    );
    final (_, one) = await call('mp3s?q=');
    expect((one['total'], one['found'], one['page'], one['pages']), (120, 120, 1, 3));
    expect([(one['songs'] as List).first['title'], (one['songs'] as List).last['title'], (one['songs'] as List).length], ['Song 001', 'Song 050', 50]);
    final (_, three) = await call('mp3s?q=&page=3');
    expect([(three['songs'] as List).first['title'], (three['songs'] as List).length, three['page']], ['Song 101', 20, 3]);
    final (_, past) = await call('mp3s?q=&page=9');
    expect(past['page'], 3, reason: 'past the end: the last page');
    final (_, ben) = await call('mp3s?q=ben&page=2');
    expect((ben['found'], ben['page'], ben['pages'], (ben['songs'] as List).first['title']), (60, 2, 2, 'Song 111'));
    final (_, none) = await call('mp3s?q=zzz');
    expect((none['found'], none['page'], none['pages'], (none['songs'] as List).length), (0, 1, 1, 0));
  });

  test('the MP3s tab: shown only with MP3s; all by title, or found by words; reserved by its path, with no melody', () async {
    final token = await join('Ana');
    expect((await call('state?token=$token')).$2['mp3s'], isNull, reason: 'none: no tab');
    server.mp3 = PartyMp3Play(
      list: () => PartyMp3s(const [
        PartySong(number: 0, title: 'Vincent', artist: 'Don McLean', path: '/m/MP3s/Don McLean - Vincent.mp3'),
        PartySong(number: 0, title: 'Kryptonite', artist: '3 Doors Down', path: 'mp3:7'),
      ]),
    );
    expect((await call('state?token=$token')).$2['mp3s'], 2, reason: 'how many');
    final (_, all) = await call('mp3s?q=');
    expect([for (final s in all['songs'] as List) s['title']], ['Kryptonite', 'Vincent']);
    expect([for (final s in all['songs'] as List) s['src']], ['library', 'phone']);
    expect((all['total'], all['found']), (2, 2));
    final (_, some) = await call('mp3s?q=${Uri.encodeQueryComponent('mclean')}');
    expect((some['songs'] as List).single['mp3'], '/m/MP3s/Don McLean - Vincent.mp3');
    expect((some['total'], some['found']), (2, 1));
    final (code, r) = await call('reserve', body: {'token': token, 'mp3': 'mp3:7', 'melody': false});
    expect(code, 200);
    expect(r['title'], 'Kryptonite');
    expect(res.items, ['mp3:7']);
    expect(res.melodyOf('mp3:7'), isNull, reason: 'no melody for an MP3');
    final queue = (await call('state?token=$token')).$2['queue'] as List;
    expect(queue.single['mp3'], 'mp3:7');
    expect(queue.single['src'], 'library');
    expect(queue.single['title'], 'Kryptonite');
    expect((await call('reserve', body: {'token': token, 'mp3': '/elsewhere/x.mp3'})).$1, 404, reason: 'only the host\'s MP3s');
  });

  test('a guest makes their own song a duet; the queue shows both, and only the owner may', () async {
    final ana = await join('Ana');
    final ben = await join('Ben');
    await call('reserve', body: {'token': ana, 'number': 21});
    expect((await call('duet', body: {'token': ben, 'number': 21, 'with': 'Ben'})).$1, 403);
    expect((await call('duet', body: {'token': ana, 'number': 21, 'with': 'Ana'})).$1, 400);
    expect((await call('duet', body: {'token': ana, 'number': 21, 'with': ' Ben '})).$2['ok'], isTrue);
    expect(res.partnerOf('pack:000021'), 'Ben');
    final (_, state) = await call('state?token=$ana');
    final row = (state['queue'] as List).single as Map;
    expect(row['singer'], 'Ana & Ben');
    expect(row['with'], 'Ben');
    expect(row['mine'], isTrue);
    await call('duet', body: {'token': ana, 'number': 21, 'with': ''});
    expect(res.partnerOf('pack:000021'), isNull);
  });


  test('a request that carries far too much is turned away', () async {
    // It is told so, or the line is simply closed on it while it still sends.
    try {
      expect((await call('join', body: {'name': 'x' * 20000})).$1, 413);
    } on HttpException catch (_) {
    } on SocketException catch (_) {}
    expect(server.guestCount.value, 0);
  });

  test('the party can be full', () async {
    final small = PartyServer(reservations: res, search: (_, __) => const [], byNumber: (_) => null, nowPlaying: () => null, maxGuests: 1);
    await small.start(wanted: 0);
    addTearDown(small.dispose);
    Future<int> ask(String name) async {
      final req = await client.postUrl(Uri.parse('http://127.0.0.1:${small.port}/api/join?r=${small.room}'));
      req.write(jsonEncode({'name': name}));
      final reply = await req.close();
      await reply.drain<void>();
      return reply.statusCode;
    }

    expect(await ask('Ana'), 200);
    expect(await ask('Ben'), 409);
  });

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
    expect(body['error'], contains('new code'));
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

  test('a song reserved without the melody carries that choice already when the stage first hears of it (nothing playing: it starts at once)', () async {
    final ana = await join('Ana');
    bool? seen;
    void started() {
      if (res.items.isNotEmpty && seen == null) {
        seen = res.melodyOf(res.items.first);
        // The stage takes it at once, as when nothing plays.
        res.forget(res.items.first);
      }
    }

    res.addListener(started);
    addTearDown(() => res.removeListener(started));
    await call('reserve', body: {'token': ana, 'number': 21, 'melody': false});
    expect(seen, isFalse);
    expect(res.nowMelody, isFalse);
  });

  test('a song reserved straight from a folder (not one of the party\'s songs) shows by its name, never its path', () async {
    final ana = await join('Ana');
    const file = '/storage/emulated/0/MyKarFiles/Pop/My_Way - Frank Sinatra.kar';
    const numbered = '/storage/emulated/0/RemoteTunes/MyKarMid/700012 - Bohemian Rhapsody - Queen.mid';
    res.reserve(file);
    res.reserve(numbered);
    final queue = (await call('state?token=$ana')).$2['queue'] as List;
    expect([for (final q in queue) (q as Map)['title']], ['My Way - Frank Sinatra', 'Bohemian Rhapsody - Queen']);
    final host = (await call('hstate?k=${server.hostKey}')).$2;
    expect([for (final q in host['queue'] as List) (q as Map)['title']], ['My Way - Frank Sinatra', 'Bohemian Rhapsody - Queen']);
    expect([for (final q in host['queue'] as List) (q as Map)['number']], [0, 700012]);
    now = file;
    expect((await call('state?token=$ana')).$2['now']['title'], 'My Way - Frank Sinatra');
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
    expect(state['now'], {'title': 'Waterloo', 'singer': 'Ana', 'canVote': false, 'myVote': null});
    expect((state['queue'] as List).length, 1);
    // A song started by hand does not borrow the last singer's name.
    now = 'pack:000001';
    state = (await call('state?token=$ben')).$2;
    expect(state['now'], {'title': 'Boom Boom', 'singer': null, 'canVote': false, 'myVote': null});
    expect((await call('state?token=nope')).$1, 401);
  });

  test('the host page and its buttons need the host key, which guests do not have', () async {
    Future<(int, String)> get(String path) async {
      final req = await client.getUrl(Uri.parse('http://127.0.0.1:${server.port}$path'));
      final res = await req.close();
      return (res.statusCode, await res.transform(utf8.decoder).join());
    }

    // Without the key the page still opens: it asks for the host passkey, and its APIs say no until then.
    expect((await get('/host')).$1, 200);
    expect((await get('/host?r=${server.room}&k=wrong')).$2, contains('Host passkey'));
    final page = await get('/host?r=${server.room}&k=${server.hostKey}');
    expect(page.$1, 200);
    expect(page.$2, contains('Karaoke host'));
    expect((await call('hstate?k=nope')).$1, 403);
    expect((await call('hstate')).$1, 403, reason: 'the room code alone is not enough');
    final k = server.hostKey;

    var toggled = 0, stopped = 0;
    server.hostControl = PartyHostControl(togglePlay: () async => toggled++, stop: () async => stopped++, playing: () => true);
    await call('hplay?k=$k', body: const {});
    await call('hstop?k=$k', body: const {});
    expect([toggled, stopped], [1, 1]);

    res.reserve('pack:000021', by: 'Ana');
    res.reserve('pack:000022', by: 'Ben');
    res.reserve('pack:000023', by: 'Ana');
    var state = (await call('hstate?k=$k')).$2;
    expect((state['queue'] as List).map((q) => q['number']), [21, 22, 23]);
    await call('hnext?k=$k', body: {'index': 2});
    expect(res.items.first, 'pack:000023');
    await call('hup?k=$k', body: {'index': 2});
    expect(res.items, ['pack:000023', 'pack:000022', 'pack:000021']);
    await call('hremove?k=$k', body: {'index': 2});
    expect(res.items, ['pack:000023', 'pack:000022']);
    expect((await call('hremove?k=$k', body: {'index': 9})).$1, 404);
    expect((await call('hadd?k=$k', body: {'number': 21})).$1, 200);
    expect(res.items.last, 'pack:000021');
    expect((await call('hadd?k=$k', body: {'number': 21})).$1, 409, reason: 'waiting already');
    await call('hclear?k=$k', body: const {});
    expect(res.isEmpty, isTrue);

    // The host's playlists: listed (not the empty ones), and one drops its songs into the queue under the host's name.
    SharedPreferences.setMockInitialValues({});
    final lists = KaraokePlaylists();
    await lists.load();
    final friday = (await lists.create('Friday', ['pack:000021', 'pack:000022']))!;
    await lists.create('Empty', const []);
    expect((await call('hstate?k=$k')).$2.containsKey('lists'), isFalse, reason: 'none offered without the stage');
    server.playlists = lists;
    expect(((await call('hstate?k=$k')).$2['lists'] as List).map((l) => l['name']), ['Friday']);
    res.reserve('pack:000022', by: 'Ana');
    final added = await call('haddlist?k=$k', body: {'id': friday.id});
    expect(added.$2['said'], contains('1 song of "Friday"'));
    expect(res.items, ['pack:000022', 'pack:000021']);
    expect((await call('haddlist?k=$k', body: {'id': friday.id})).$1, 409);
    expect((await call('haddlist?k=$k', body: {'id': 'gone'})).$1, 404);
    expect((await call('haddlist?k=nope', body: {'id': friday.id})).$1, 403);
    // In which order: as listed (Waterloo, Dancing Queen) or A to Z by title.
    await call('hclear?k=$k', body: const {});
    await call('haddlist?k=$k', body: {'id': friday.id, 'order': 'az'});
    expect(res.items, ['pack:000022', 'pack:000021']);
    await call('hclear?k=$k', body: const {});
    await call('haddlist?k=$k', body: {'id': friday.id, 'order': 'listed'});
    expect(res.items, ['pack:000021', 'pack:000022']);
    await call('hclear?k=$k', body: const {});
    await call('haddlist?k=$k', body: {'id': friday.id, 'order': 'shuffle'});
    expect(res.items.toSet(), {'pack:000021', 'pack:000022'});
    await call('hclear?k=$k', body: const {});
    await call('haddlist?k=$k', body: {'id': friday.id, 'order': 'az'}); // the queue as it was, for what comes next

    // The queue saved as a playlist on this phone, then got as a file for the host's own phone (each song with its name).
    expect((await call('hsavequeue?k=$k', body: {'name': ' '})).$1, 400);
    final saved = await call('hsavequeue?k=$k', body: {'name': 'Tonight'});
    expect(saved.$2['said'], 'Saved "Tonight" (2 songs).');
    final id = saved.$2['savedId'] as String;
    expect(lists.lists.firstWhere((l) => l.id == id).songs, ['pack:000022', 'pack:000021']);
    final req = await client.getUrl(Uri.parse('http://127.0.0.1:${server.port}/api/hlistfile?id=$id&r=${server.room}&k=$k'));
    final file = await req.close();
    expect(file.headers.value('content-disposition'), contains('karaoke playlist - Tonight.json'));
    final read = readKaraokePlaylists(Uint8List.fromList(await file.fold<List<int>>([], (a, b) => a..addAll(b))))!;
    expect(read.single.name, 'Tonight');
    expect(read.single.songs, hasLength(2));
    expect(read.single.songs.every((x) => x.title.isNotEmpty), isTrue);
    final denied = await (await client.getUrl(Uri.parse('http://127.0.0.1:${server.port}/api/hlistfile?id=$id&r=${server.room}&k=nope'))).close();
    expect(denied.statusCode, 403);
    await denied.drain<void>();
  });

  test('a guest can report the song being sung, only when one is', () async {
    final reported = <String>[];
    server.dispose();
    server = PartyServer(
      reservations: res,
      search: (w, l) => const [],
      byNumber: (n) => _songs.where((s) => s.number == n).firstOrNull,
      nowPlaying: () => now,
      onReport: (by, song, reason) => reported.add('$by|${song.number}|$reason'),
      addressesOf: () async => ['192.168.1.20'],
      random: Random(1),
    );
    await server.start(wanted: 0);
    final ana = await join('Ana');
    expect((await call('report', body: {'token': ana, 'reason': 'Out of time'})).$1, 409, reason: 'nothing is being sung');
    now = 'pack:000021';
    expect((await call('report', body: {'token': ana, 'reason': 'Out of time'})).$1, 200);
    expect((await call('report', body: {'token': 'nope', 'reason': 'x'})).$1, 401);
    expect(reported, ['Ana|21|Out of time']);
  });

  test('a guest puts their own songs in order, never moving other people\'s', () async {
    final ana = await join('Ana');
    final ben = await join('Ben');
    await call('reserve', body: {'token': ana, 'number': 21});
    await call('reserve', body: {'token': ben, 'number': 22});
    await call('reserve', body: {'token': ana, 'number': 23});
    expect(res.items, ['pack:000021', 'pack:000022', 'pack:000023']);
    expect((await call('move', body: {'token': ana, 'number': 23, 'dir': -1})).$1, 200);
    expect(res.items, ['pack:000023', 'pack:000022', 'pack:000021'], reason: 'Ana\'s two songs swapped places; Ben\'s stayed');
    expect((await call('move', body: {'token': ana, 'number': 23, 'dir': -1})).$1, 409, reason: 'already her first');
    expect((await call('move', body: {'token': ben, 'number': 21, 'dir': 1})).$1, 403, reason: 'not his song');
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

  group('with the party rules', () {
    late PartyRules rules;
    late PartyServer ruled;

    Future<(int, Map<String, dynamic>)> callRuled(String path, {Map<String, dynamic>? body}) async {
      final sep = path.contains('?') ? '&' : '?';
      final uri = Uri.parse('http://127.0.0.1:${ruled.port}/api/$path${sep}r=${ruled.room}');
      final req = body == null ? await client.getUrl(uri) : await client.postUrl(uri);
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(body));
      }
      final r = await req.close();
      return (r.statusCode, jsonDecode(await r.transform(utf8.decoder).join()) as Map<String, dynamic>);
    }

    Future<String> joinRuled(String name) async => (await callRuled('join', body: {'name': name})).$2['token'] as String;

    setUp(() async {
      rules = PartyRules(reservations: res, random: Random(2));
      ruled = PartyServer(
        reservations: res,
        rules: rules,
        search: (_, __) => const [],
        byNumber: (n) => _songs.where((s) => s.number == n).firstOrNull,
        nowPlaying: () => now,
        addressesOf: () async => ['192.168.1.20'],
        random: Random(1),
      );
      await ruled.start(wanted: 0);
    });
    tearDown(() => ruled.dispose());

    test('with Reyna numbers on, a number searched is a Reyna number: that song first, then those starting so; not our numbers', () async {
      // Reyna 2835 is our 21 (as Smooth Criminal is Reyna 2835, our 25686); our 20 is Reyna 9140, so a search for 20 is not it.
      MachineNumbers.current = MachineNumbers('Reyna', {2835: 21, 28350: 22, 9140: 20, 20: 23});
      addTearDown(() => MachineNumbers.current = null);
      rules.machineNumbers = true;
      List<Object?> numbers(Map<String, dynamic> j) => [for (final s in j['songs'] as List) (s as Map)['number']];
      expect(numbers((await callRuled('songs?q=2835')).$2), [21, 22]);
      expect(numbers((await callRuled('songs?q=9140')).$2), [20]);
      expect(numbers((await callRuled('songs?q=20')).$2), [23], reason: 'Reyna 20, not our song 20');
      expect(((await callRuled('songs?q=2835')).$2['songs'] as List).first['shown'], '2835');
      rules.machineNumbers = false;
      expect(numbers((await callRuled('songs?q=2835')).$2), isEmpty, reason: 'off: the usual search (none in this test)');
    });

    test("joining lists the guest as a singer, and the host's name cannot be taken", () async {
      await joinRuled('Ana');
      final host = (await callRuled('join', body: {'name': 'host'})).$2['name'];
      expect(rules.singers.keys, contains('Ana'));
      expect(host, 'host 2');
    });

    test('the limit and the duplicates come from the rules', () async {
      rules.limit = 1;
      final ana = await joinRuled('Ana');
      expect((await callRuled('reserve', body: {'token': ana, 'number': 21})).$1, 200);
      final again = await callRuled('reserve', body: {'token': ana, 'number': 22});
      expect(again.$1, 409);
      expect(again.$2['error'], contains('limit'));
    });

    test('guests may be stopped from taking songs out', () async {
      final ana = await joinRuled('Ana');
      await callRuled('reserve', body: {'token': ana, 'number': 21});
      rules.guestsRemove = false;
      expect((await callRuled('remove', body: {'token': ana, 'number': 21})).$1, 403);
      expect((await callRuled('state?token=$ana')).$2['canRemove'], isFalse);
    });

    test('the guest who sings can stop the song, the others cannot, and the host may switch that off', () async {
      var stopped = 0;
      ruled.hostControl = PartyHostControl(togglePlay: () async {}, stop: () async => stopped++, playing: () => true);
      final ana = await joinRuled('Ana');
      final ben = await joinRuled('Ben');
      expect((await callRuled('stop', body: {'token': ana})).$1, 403, reason: 'nothing plays');
      rules.startSong(title: 'Waterloo', singer: 'Ana');
      now = 'pack:000021';
      expect((await callRuled('state?token=$ana')).$2['now']['canStop'], isTrue);
      expect((await callRuled('state?token=$ben')).$2['now']['canStop'], isNull);
      expect((await callRuled('stop', body: {'token': ben})).$1, 403);
      expect((await callRuled('stop', body: {'token': 'nope'})).$1, 401);
      expect(stopped, 0);
      expect((await callRuled('stop', body: {'token': ana})).$1, 200);
      expect(stopped, 1);
      rules.guestsStop = false;
      expect((await callRuled('stop', body: {'token': ana})).$1, 403);
    });

    test('the singer (and their duet partner) turns the guide melody on or off while singing; others cannot; the host may say no', () async {
      int? melody = 100;
      final set = <int>[];
      ruled.hostControl = PartyHostControl(
        togglePlay: () async {},
        stop: () async {},
        playing: () => true,
        melody: () => melody,
        setMelody: (level) async {
          set.add(level);
          melody = level;
        },
      );
      final ana = await joinRuled('Ana');
      final ben = await joinRuled('Ben');
      final cy = await joinRuled('Cy');
      expect((await callRuled('melody', body: {'token': ana, 'on': false})).$1, 403, reason: 'nothing plays');
      rules.startSong(title: 'Waterloo', singer: 'Ana', partner: 'Ben');
      now = 'pack:000021';
      expect((await callRuled('state?token=$ana')).$2['now']['melody'], 100);
      expect((await callRuled('state?token=$ben')).$2['now']['melody'], 100, reason: 'the duet partner sings too');
      expect((await callRuled('state?token=$cy')).$2['now']['melody'], isNull);
      expect((await callRuled('melody', body: {'token': cy, 'on': false})).$1, 403);
      // Each tap one step louder: 100 goes to 0, then 25...
      var r = await callRuled('melody', body: {'token': ana});
      expect(r.$1, 200);
      expect(r.$2['melody'], 0);
      r = await callRuled('melody', body: {'token': ben});
      expect(r.$2['melody'], 25);
      await callRuled('melody', body: {'token': ana, 'level': 75});
      await callRuled('melody', body: {'token': ana, 'on': true});
      expect(set, [0, 25, 75, 100]);
      melody = null; // a song with no melody found
      expect((await callRuled('state?token=$ana')).$2['now']['melody'], isNull);
      expect((await callRuled('melody', body: {'token': ana, 'on': true})).$1, 403);
      melody = 100;
      rules.singerMelody = false;
      expect((await callRuled('state?token=$ana')).$2['now']['melody'], isNull);
      expect((await callRuled('state?token=$ana')).$2['melodyChoice'], isFalse);
      expect((await callRuled('melody', body: {'token': ana, 'on': false})).$1, 403);
      expect(set, [0, 25, 75, 100]);
    });

    test('the singer (and their duet partner) makes their song higher, lower, faster or slower, a little way only; others cannot; the host may say no', () async {
      int? key = 0, tempo = 0;
      final said = <String>[];
      ruled.onTuned = said.add;
      ruled.hostControl = PartyHostControl(
        togglePlay: () async {},
        stop: () async {},
        playing: () => true,
        key: () => key,
        changeKey: (d) async => key = key! + d,
        tempo: () => tempo,
        changeTempo: (d) async => tempo = tempo! + 5 * d,
      );
      final ana = await joinRuled('Ana');
      final ben = await joinRuled('Ben');
      final cy = await joinRuled('Cy');
      expect((await callRuled('tune', body: {'token': ana, 'what': 'key', 'd': 1})).$1, 403, reason: 'nothing plays');
      rules.startSong(title: 'Waterloo', singer: 'Ana', partner: 'Ben');
      now = 'pack:000021';
      expect((await callRuled('state?token=$ana')).$2['now']['tune'], {'key': 0, 'tempo': 0, 'keyLimit': 4, 'tempoLimit': 15});
      expect((await callRuled('state?token=$ben')).$2['now']['tune'], isNotNull, reason: 'the duet partner sings too');
      expect((await callRuled('state?token=$cy')).$2['now']['tune'], isNull);
      expect((await callRuled('tune', body: {'token': cy, 'what': 'key', 'd': 1})).$1, 403);
      expect((await callRuled('tune', body: {'token': ana, 'what': 'key', 'd': 2})).$1, 400, reason: 'one step at a time');
      var r = await callRuled('tune', body: {'token': ana, 'what': 'key', 'd': 1});
      expect(r.$1, 200);
      expect(r.$2['key'], 1);
      expect(said.last, 'Ana: key +1');
      r = await callRuled('tune', body: {'token': ben, 'what': 'tempo', 'd': -1});
      expect(r.$2['tempo'], -5);
      expect(said.last, 'Ben: speed 95%');
      // No further than 4 half steps, or 15 % either way.
      for (var i = 0; i < 3; i++) {
        await callRuled('tune', body: {'token': ana, 'what': 'key', 'd': 1});
      }
      expect(key, 4);
      r = await callRuled('tune', body: {'token': ana, 'what': 'key', 'd': 1});
      expect(r.$1, 409);
      expect(r.$2['error'], contains('high'));
      expect(key, 4);
      await callRuled('tune', body: {'token': ana, 'what': 'tempo', 'd': -1});
      await callRuled('tune', body: {'token': ana, 'what': 'tempo', 'd': -1});
      expect(tempo, -15);
      expect((await callRuled('tune', body: {'token': ana, 'what': 'tempo', 'd': -1})).$1, 409);
      expect(tempo, -15);
      key = null; // a song whose key cannot change (a video)
      expect((await callRuled('state?token=$ana')).$2['now']['tune'], isNull);
      key = 0;
      rules.singerTune = false;
      expect((await callRuled('state?token=$ana')).$2['now']['tune'], isNull);
      expect((await callRuled('tune', body: {'token': ana, 'what': 'key', 'd': 1})).$1, 403);
      expect(key, 0);
    });

    test('the host passkey (000000 at first) opens the host page of whatever party runs; the host changes it; guessing is slowed', () async {
      SharedPreferences.setMockInitialValues({});
      final cold = await callRuled('hlogin', body: {'pass': '000000'}); // no room code: the plain address does not know it
      expect(cold.$1, 200);
      expect(cold.$2['k'], ruled.hostKey);
      expect(cold.$2['r'], ruled.room);
      expect(cold.$2['plainPasskey'], isTrue);
      final k = ruled.hostKey;
      expect((await callRuled('hstate?k=$k')).$2['plainPasskey'], isTrue);
      expect((await callRuled('hset?k=$k', body: {'name': 'passkey', 'value': '12345'})).$1, 400, reason: 'six digits');
      expect((await callRuled('hset?k=$k', body: {'name': 'passkey', 'value': 'abcdef'})).$1, 400);
      final changed = await callRuled('hset?k=$k', body: {'name': 'passkey', 'value': '482915'});
      expect(changed.$1, 200);
      expect(changed.$2['plainPasskey'], isNull);
      expect((await SharedPreferences.getInstance()).getString(PartyServer.passkeyKey), '482915');
      expect((await callRuled('hlogin', body: {'pass': '000000'})).$1, 403);
      final ok = await callRuled('hlogin', body: {'pass': '482915'});
      expect(ok.$2['k'], k);
      expect(ok.$2['plainPasskey'], isNull);
      // Five wrong in a row: a minute with no tries, the right one included.
      for (var i = 0; i < 4; i++) {
        expect((await callRuled('hlogin', body: {'pass': '11111$i'})).$1, 403);
      }
      expect((await callRuled('hlogin', body: {'pass': '482915'})).$1, 200, reason: 'four wrong, then right: the count starts again');
      for (var i = 0; i < 5; i++) {
        await callRuled('hlogin', body: {'pass': '22222$i'});
      }
      final slowed = await callRuled('hlogin', body: {'pass': '482915'});
      expect(slowed.$1, 429);
      expect(slowed.$2['error'], contains('Try again'));
    });

    test('the passkey is kept on the device: a new party (a new code and key) takes the same one', () async {
      SharedPreferences.setMockInitialValues({PartyServer.passkeyKey: '730146'});
      final other = PartyServer(reservations: KaraokeReservations(), search: (_, __) => const [], byNumber: (_) => null, nowPlaying: () => null, addressesOf: () async => ['10.0.0.7']);
      await other.start(wanted: 0);
      addTearDown(other.dispose);
      expect(await other.passkey(), '730146');
      expect((await other.hostUrls()).every((u) => u.endsWith(':${other.port}/host')), isTrue);
    });

    test('a singer chooses with or without the melody when reserving, and changes it while the song waits', () async {
      final ana = await joinRuled('Ana');
      final ben = await joinRuled('Ben');
      expect((await callRuled('reserve', body: {'token': ana, 'number': 21, 'melody': false})).$1, 200);
      final path = ruled.reservations.items.single;
      expect(ruled.reservations.melodyOf(path), isFalse);
      final queue = (await callRuled('state?token=$ana')).$2['queue'] as List;
      expect(queue.single['melody'], isFalse);
      expect(((await callRuled('state?token=$ben')).$2['queue'] as List).single.containsKey('melody'), isFalse, reason: 'not their song');
      expect((await callRuled('melody', body: {'token': ben, 'number': 21, 'on': true})).$1, 403);
      expect((await callRuled('melody', body: {'token': ana, 'number': 21, 'on': true})).$1, 200);
      expect(ruled.reservations.melodyOf(path), isTrue);
      await callRuled('melody', body: {'token': ana, 'number': 21});
      expect(ruled.reservations.melodyOf(path), isNull, reason: 'as the setting says');
      rules.singerMelody = false;
      await callRuled('reserve', body: {'token': ben, 'number': 22, 'melody': false});
      expect(ruled.reservations.melodyOf(ruled.reservations.items.last), isNull, reason: 'the host does not let singers choose');
    });

    test("the host's page sets how loud the melody of the song being sung is, and the singers' power to change it", () async {
      SharedPreferences.setMockInitialValues({});
      final k = ruled.hostKey;
      Future<(int, Map<String, dynamic>)> set(String name, Object? value) => callRuled('hset?k=$k', body: {'name': name, 'value': value});
      int? melody;
      ruled.hostControl = PartyHostControl(togglePlay: () async {}, stop: () async {}, playing: () => true, melody: () => melody, setMelody: (level) async => melody = level);
      var st = (await callRuled('hstate?k=$k')).$2['settings'] as Map;
      expect(st.containsKey('melody'), isFalse, reason: 'no song with a melody');
      expect((await set('melody', 50)).$1, 400);
      melody = 100;
      expect((await callRuled('hstate?k=$k')).$2['settings']['melody'], 100);
      expect((await set('melody', 50)).$1, 200);
      expect(melody, 50);
      expect((await set('melody', 150)).$1, 400, reason: '0 to 100 only');
      expect((await set('melody', false)).$1, 200);
      expect(melody, 0);
      st = (await callRuled('hstate?k=$k')).$2['settings'] as Map;
      expect(st['singerMelody'], isTrue);
      await set('singerMelody', false);
      expect(rules.singerMelody, isFalse);
      expect(st['singerTune'], isTrue);
      await set('singerTune', false);
      expect(rules.singerTune, isFalse);
    });

    test("on a TV's own party the host's page shows the TV's sound settings and changes them, Try it too", () async {
      SharedPreferences.setMockInitialValues({});
      final k = ruled.hostKey;
      Future<(int, Map<String, dynamic>)> set(String name, Object? value) => callRuled('hset?k=$k', body: {'name': name, 'value': value});
      expect(((await callRuled('hstate?k=$k')).$2['settings'] as Map).containsKey('tvSound'), isFalse, reason: 'a phone\'s party');
      expect((await set('snd.buffer', 2048)).$1, 400);
      final calls = <String>[];
      var buffer = 1024;
      ruled.tvSound = (
        state: () => {'values': {'buffer': buffer}},
        set: (String name, Object? value) async {
          calls.add('$name $value');
          if (name == 'buffer') buffer = value! as int;
          return name == 'try' ? 'A song is on. Try it after this song.' : null;
        },
      );
      expect(((await callRuled('hstate?k=$k')).$2['settings'] as Map)['tvSound'], {'values': {'buffer': 1024}});
      expect((await set('snd.buffer', 2048)).$1, 200);
      expect(((await callRuled('hstate?k=$k')).$2['settings'] as Map)['tvSound'], {'values': {'buffer': 2048}});
      final tried = await set('snd.try', true);
      expect(tried.$1, 400);
      expect(tried.$2['error'], 'A song is on. Try it after this song.');
      expect(calls, ['buffer 2048', 'try true']);
    });

    test("the host's page changes the room's settings mid-party, and the volume and key while a song plays", () async {
      SharedPreferences.setMockInitialValues({});
      final k = ruled.hostKey;
      Future<(int, Map<String, dynamic>)> set(String name, Object? value) => callRuled('hset?k=$k', body: {'name': name, 'value': value});
      var st = (await callRuled('hstate?k=$k')).$2['settings'] as Map;
      expect(st['locked'], isFalse);
      expect(st.containsKey('volume'), isFalse, reason: 'no stage to ask');
      expect(st.containsKey('key'), isFalse);

      expect((await set('locked', true)).$1, 200);
      expect(rules.locked, isTrue);
      await set('limit', 5);
      expect(rules.limit, 5);
      expect((await set('limit', 50)).$1, 400, reason: 'not one of the choices');
      expect(rules.limit, 5);
      await set('fair', false);
      expect(rules.mode, QueueMode.normal);
      expect(res.fair, isFalse);
      expect(st['photos'], isFalse, reason: 'off at first');
      expect(st['keepPhotos'], isFalse, reason: 'off at first');
      for (final name in ['scoring', 'quiet', 'guestsRemove', 'guestsStop', 'youtube', 'photos', 'keepPhotos']) {
        final before = (await callRuled('hstate?k=$k')).$2['settings'][name] as bool;
        expect((await set(name, !before)).$1, 200, reason: name);
        expect((await callRuled('hstate?k=$k')).$2['settings'][name], !before, reason: name);
      }
      expect((await set('quiet', 'yes')).$1, 400);
      expect((await set('port', 9000)).$1, 400, reason: 'not changed from the host page');
      expect((await callRuled('hset?k=nope', body: {'name': 'locked', 'value': false})).$1, 403);
      expect(rules.locked, isTrue);
      // Kept for the next party (the lock is not: it opens again).
      expect((await SharedPreferences.getInstance()).getInt('party_limit'), 5);

      var volume = 0.5;
      int? key;
      final moved = <int>[];
      ruled.hostControl = PartyHostControl(
        togglePlay: () async {},
        stop: () async {},
        playing: () => true,
        volume: () => volume,
        setVolume: (v) async => volume = v,
        key: () => key,
        changeKey: (d) async => moved.add(d),
      );
      st = (await callRuled('hstate?k=$k')).$2['settings'] as Map;
      expect(st['volume'], 50);
      expect(st.containsKey('key'), isFalse, reason: 'no song whose key can change');
      expect((await set('key', 1)).$1, 400);
      await set('volume', 70);
      expect(volume, 0.7);
      await set('volume', 250);
      expect(volume, 1.0);
      key = 0;
      expect((await callRuled('hstate?k=$k')).$2['settings']['key'], 0);
      await set('key', 1);
      await set('key', -3);
      expect(moved, [1, -1], reason: 'one half step at a time');
    });

    test("the host's page changes the party's flow, scoring and queue rules, only to the phone's choices", () async {
      SharedPreferences.setMockInitialValues({});
      final k = ruled.hostKey;
      Future<int> set(String name, Object? value) async => (await callRuled('hset?k=$k', body: {'name': name, 'value': value})).$1;
      Future<Map> settings() async => (await callRuled('hstate?k=$k')).$2['settings'] as Map;
      var st = await settings();
      expect(st['choices']['cooldown'], [for (var s = 0; s <= 300; s += 15) s]);
      expect(st['choices']['duetTurns'], [for (final t in DuetTurns.values) [t.name, t.label]]);
      expect(st['choices']['scoreLevel'].map((c) => c[0]), ['easy', 'normal', 'hard']);

      for (final name in ['announce', 'announceSpeak', 'countdown', 'countToWords', 'countBreaks', 'instrumentalTimer', 'getReady', 'breakCard', 'autoScore', 'confettiAlways', 'topVotedOnly', 'preventDuplicates', 'allowFirst', 'shareLists', 'bgvRotate', 'quietNoSongs', 'tvSounds', 'collageText', 'collageSong', 'collageSinger', 'collageDate', 'collageApp']) {
        final before = st[name] as bool;
        expect(await set(name, !before), 200, reason: name);
        expect((await settings())[name], !before, reason: name);
        expect(await set(name, 1), 400, reason: name);
      }
      expect(await set('cooldown', 45), 200);
      expect(rules.cooldown, 45);
      expect(await set('cooldown', 44), 400, reason: 'not one of the choices');
      expect(await set('getReadySeconds', 30), 200);
      expect(rules.getReadySeconds, 30);
      expect(await set('confettiMs', 6000), 200);
      expect(rules.confettiMs, 6000);
      expect(await set('bgvEvery', 7), 400);
      expect(await set('duetTurns', 'line'), 200);
      expect(rules.duetTurns, DuetTurns.line);
      expect(await set('duetTurns', 'word'), 400);
      expect(await set('scoreLevel', 'hard'), 200);
      expect(rules.scoreLevel, ScoreLevel.hard);
      expect(await set('quietFrom', 21 * 60 + 30), 200);
      expect(rules.quietFrom, 21 * 60 + 30);
      expect(await set('quietTo', 25), 400, reason: 'on the half hour only');
      expect(await set('quietTo', 24 * 60), 400);
      // Kept for the next party, like the phone's own settings.
      expect((await SharedPreferences.getInstance()).getInt('party_cooldown'), 45);
    });

    test("the host's page changes the speed and the background through the stage", () async {
      final k = ruled.hostKey;
      Future<(int, Map<String, dynamic>)> set(String name, Object? value) => callRuled('hset?k=$k', body: {'name': name, 'value': value});
      int? tempo;
      final sped = <int>[];
      var bg = (kind: 'colors', video: null as String?, videos: ['Beach.mp4', 'City.mp4']);
      final asked = <String>[];
      var nexts = 0;
      ruled.hostControl = PartyHostControl(
        togglePlay: () async {},
        stop: () async {},
        playing: () => true,
        tempo: () => tempo,
        changeTempo: (d) async => sped.add(d),
        background: () => bg,
        setBackground: (kind, video) {
          asked.add('$kind ${video ?? ''}'.trim());
          if (kind == 'video' && !bg.videos.contains(video)) return 'That video is not in RemoteTunes/BGV.';
          bg = (kind: kind, video: video, videos: bg.videos);
          return null;
        },
        nextVideo: () {
          nexts++;
          return null;
        },
      );
      var st = (await callRuled('hstate?k=$k')).$2['settings'] as Map;
      expect(st.containsKey('tempo'), isFalse, reason: 'no song whose speed can change');
      expect((await set('tempo', 1)).$1, 400);
      expect(st['background'], {'kind': 'colors', 'video': null, 'videos': ['Beach.mp4', 'City.mp4']});
      tempo = 10;
      expect((await callRuled('hstate?k=$k')).$2['settings']['tempo'], 10);
      await set('tempo', 5);
      await set('tempo', -1);
      expect(sped, [1, -1], reason: 'one step at a time');

      expect((await set('background', {'kind': 'video', 'video': 'City.mp4'})).$1, 200);
      expect((await callRuled('hstate?k=$k')).$2['settings']['background']['video'], 'City.mp4');
      final wrong = await set('background', {'kind': 'video', 'video': 'Nope.mp4'});
      expect((wrong.$1, wrong.$2['error']), (400, 'That video is not in RemoteTunes/BGV.'));
      expect((await set('background', 'video')).$1, 400);
      await set('background', {'kind': 'camera'});
      expect(asked, ['video City.mp4', 'video Nope.mp4', 'camera']);
      expect((await set('nextVideo', true)).$1, 200);
      expect(nexts, 1);
    });

    test('guests share lists with everyone, and give them to the host', () async {
      final ana = await joinRuled('Ana');
      final ben = await joinRuled('Ben');
      final songs = [
        {'number': 21, 'title': _songs.firstWhere((s) => s.number == 21).title, 'artist': _songs.firstWhere((s) => s.number == 21).artist},
        {'number': 0, 'title': 'Not at this party', 'artist': 'Nobody'},
      ];
      Map<String, dynamic> share(String name, {String to = 'all', String? token, Object? list}) => {'token': token ?? ana, 'to': to, 'name': name, 'songs': list ?? songs};

      expect((await callRuled('sharelist', body: share('x', token: 'nope'))).$1, 401);
      expect((await callRuled('sharelist', body: share('  '))).$1, 400);
      expect((await callRuled('sharelist', body: share('x', list: [songs[1]]))).$1, 409, reason: 'none of them is here');
      expect((await callRuled('sharelist', body: share('x', to: 'host'))).$1, 403, reason: 'no one takes lists');
      final done = await callRuled('sharelist', body: share('Ana  favorites'));
      expect((done.$1, done.$2['songs']), (200, 1));
      await callRuled('sharelist', body: share('ana favorites'));
      expect((await callRuled('state?token=$ben')).$2['sharing'], {'lists': 1, 'host': false}, reason: 'the same name replaces');

      final lists = (await callRuled('shared?token=$ben')).$2['lists'] as List;
      final id = lists.single['id'] as String;
      expect((lists.single['by'], lists.single['count'], lists.single['mine']), ('Ana', 1, false));
      expect(jsonEncode(lists), isNot(contains(ana)), reason: 'her secret stays hers');
      expect(((await callRuled('shared?token=$ben&id=$id')).$2['songs'] as List).single['number'], 21);
      expect((await callRuled('shared?token=$ben&id=nope')).$1, 404);
      expect((await callRuled('shared?token=nope')).$1, 401);

      expect((await callRuled('unshare', body: {'token': ben, 'id': id})).$1, 403, reason: 'not his');
      expect((await callRuled('unshare', body: {'token': ana, 'id': id})).$1, 200);
      for (final n in ['a', 'b', 'c']) {
        expect((await callRuled('sharelist', body: share(n))).$1, 200);
      }
      expect((await callRuled('sharelist', body: share('d'))).$1, 409, reason: 'three are enough');

      ruled.takeList = (_) async => '';
      expect((await callRuled('sharelist', body: share('For you', to: 'host'))).$1, 200);
      final gift = ruled.shared.gifts.single;
      expect((gift.name, gift.by), ('For you', 'Ana'));
      expect(ruled.shared.lists, hasLength(3), reason: 'the other guests do not see it');
      await ruled.shared.endParty();
      expect(ruled.shared.lists, isEmpty);
      expect(ruled.shared.gifts, hasLength(1), reason: 'it waits for an answer');

      // The host's page shows it; the TV takes it into the queue, sung by the guest who gave it.
      final k = ruled.hostKey;
      ruled.takeList = ruled.queueList;
      final gifts = (await callRuled('hstate?k=$k')).$2['gifts'] as List;
      expect((gifts.single['name'], gifts.single['by'], gifts.single['songs']), ('For you', 'Ana', 1));
      expect((await callRuled('hgift?k=$k', body: {'id': 'nope', 'take': true})).$1, 404);
      final took = await callRuled('hgift?k=$k', body: {'id': gift.id, 'take': true});
      expect(took.$1, 200);
      expect(took.$2['said'], contains('in the queue'));
      expect(res.items, contains(_songs.firstWhere((s) => s.number == 21).path));
      expect(res.whoOf(_songs.firstWhere((s) => s.number == 21).path, 'Host'), 'Ana');
      expect(ruled.shared.gifts, isEmpty);
      expect((await callRuled('hstate?k=$k')).$2.containsKey('gifts'), isFalse);

      rules.shareLists = false;
      expect((await callRuled('sharelist', body: share('e'))).$1, 403);
      expect((await callRuled('state?token=$ana')).$2['sharing'], isNull);
    });

    test('guests score the singer, the singer cannot, and the last result is shown', () async {
      final ana = await joinRuled('Ana');
      final ben = await joinRuled('Ben');
      rules.startSong(title: 'Waterloo', singer: 'Ana');
      now = 'pack:000021';
      expect((await callRuled('state?token=$ana')).$2['now']['canVote'], isFalse);
      expect((await callRuled('state?token=$ben')).$2['now']['canVote'], isTrue);
      expect((await callRuled('vote', body: {'token': ana, 'score': 100})).$1, 409);
      expect((await callRuled('vote', body: {'token': ben, 'score': 88})).$1, 200);
      expect((await callRuled('state?token=$ben')).$2['now']['myVote'], 88);
      final again = await joinRuled('Ben again');
      expect((await callRuled('vote', body: {'token': again, 'score': 1})).$1, 409, reason: 'one phone, one vote');
      expect((await callRuled('vote', body: {'token': ben, 'score': 88})).$1, 200, reason: 'its own may be changed');
      expect((await callRuled('vote', body: {'token': ben, 'score': 'lots'})).$1, 400);
      rules.finishSong();
      now = null;
      final last = (await callRuled('state?token=$ben')).$2['last'] as Map;
      expect((last['title'], last['singer'], last['score'], last['tier']), ('Waterloo', 'Ana', 88, 'GREAT JOB'));
    });
  });

  test('a guest\'s keypad digit goes to the stage to be said; only one digit, only from a guest', () async {
    final heard = <String>[];
    final ana = await join('Ana');
    expect((await call('digit', body: {'token': ana, 'd': '4'})).$1, 200, reason: 'no stage listening: nothing to do');
    server.onDigit = heard.add;
    expect((await call('digit', body: {'token': ana, 'd': '4'})).$1, 200);
    expect((await call('digit', body: {'token': ana, 'd': '42'})).$1, 400);
    expect((await call('digit', body: {'token': ana, 'd': 'x'})).$1, 400);
    expect((await call('digit', body: {'token': 'nope', 'd': '1'})).$1, 401);
    expect(heard, ['4']);
  });

  test("a guest's keypad: the whole number typed goes to the screen with their name (delete and clear too); digits are said", () async {
    final heard = <String>[];
    final typed = <(String, String)>[];
    final ana = await join('Ana');
    server.onDigit = heard.add;
    server.onTyped = (who, t) => typed.add((who, t));
    await call('digit', body: {'token': ana, 'd': '4', 'typed': '4'});
    await call('digit', body: {'token': ana, 'd': '2', 'typed': '42'});
    expect((await call('digit', body: {'token': ana, 'd': '', 'typed': '4'})).$1, 200, reason: 'delete: nothing to say');
    await call('digit', body: {'token': ana, 'd': '', 'typed': ''});
    expect((await call('digit', body: {'token': ana, 'd': '', 'typed': '1234567'})).$1, 400);
    expect((await call('digit', body: {'token': ana, 'd': ''})).$1, 400, reason: 'nothing at all');
    expect(heard, ['4', '2']);
    expect(typed, [('Ana', '4'), ('Ana', '42'), ('Ana', '4'), ('Ana', '')]);
  });

  test('guests cheer while someone sings: a few seconds apart each, boo only when the host allows it', () async {
    final played = <String>[];
    final ana = await join('Ana'), ben = await join('Ben');
    var (code, j) = await call('sound', body: {'token': ana, 'sound': 'cheer'});
    expect(code, 403, reason: 'no sounds where nothing plays them');
    server.onSound = (s) async => played.add(s);
    var (_, st) = await call('state?token=$ana');
    expect(st['sounds'], {'boo': false});
    (code, j) = await call('sound', body: {'token': ana, 'sound': 'cheer'});
    expect(code, 409, reason: 'nobody is singing');
    now = 'pack:000021';
    (code, j) = await call('sound', body: {'token': ana, 'sound': 'cheer'});
    expect((code, j['ok']), (200, true));
    expect(played, ['cheer']);
    (code, j) = await call('sound', body: {'token': ana, 'sound': 'applause'});
    expect(code, 429);
    expect(j['wait'], greaterThan(0));
    (code, j) = await call('sound', body: {'token': ben, 'sound': 'boo'});
    expect(code, 403, reason: 'no boo without the host');
    (code, j) = await call('sound', body: {'token': ben, 'sound': 'nonsense'});
    expect(code, 403);
    (code, j) = await call('sound', body: {'token': 'nobody', 'sound': 'cheer'});
    expect(code, 401);
  });

  test('the rules turn the sounds off, and boo on', () async {
    final rules = PartyRules(reservations: KaraokeReservations());
    final played = <String>[];
    final s = PartyServer(reservations: rules.reservations, rules: rules, search: (_, __) => const [], byNumber: (_) => null, nowPlaying: () => 'x', addressesOf: () async => const [])
      ..onSound = (x) async => played.add(x);
    await s.start(wanted: 0);
    addTearDown(s.stop);
    Future<(int, Map<String, dynamic>)> at(String path, [Map<String, dynamic>? body]) async {
      final uri = Uri.parse('http://127.0.0.1:${s.port}/api/$path${path.contains('?') ? '&' : '?'}r=${s.room}');
      final req = body == null ? await client.getUrl(uri) : await client.postUrl(uri);
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(body));
      }
      final r = await req.close();
      return (r.statusCode, jsonDecode(await r.transform(utf8.decoder).join()) as Map<String, dynamic>);
    }

    final t = (await at('join', {'name': 'Ana'})).$2['token'] as String;
    rules.guestBoo = true;
    expect((await at('sound', {'token': t, 'sound': 'boo'})).$1, 200);
    expect(played, ['boo']);
    rules.guestSounds = false;
    expect((await at('state?token=$t')).$2.containsKey('sounds'), isFalse);
    expect((await at('sound', {'token': t, 'sound': 'cheer'})).$1, 403);
  });

  test('guests see and download this party\'s collages; earlier parties only when the host allows it', () async {
    final dir = Directory.systemTemp.createTempSync('party_photos');
    addTearDown(() => dir.deleteSync(recursive: true));
    Directory('${dir.path}/2026-12-01 20-00').createSync();
    File('${dir.path}/2026-12-01 20-00/2026-12-01 20-30-00 Ben - Waterloo.jpg').writeAsBytesSync([0xFF, 0xD8, 1, 0xFF, 0xD9]);
    Directory('${dir.path}/2026-12-14 19-00').createSync();
    File('${dir.path}/2026-12-14 19-00/2026-12-14 19-10-00 Ana - Now.jpg').writeAsBytesSync([0xFF, 0xD8, 2, 0xFF, 0xD9]);
    final rules = PartyRules(reservations: KaraokeReservations())..photos = true;
    final s = PartyServer(reservations: rules.reservations, rules: rules, search: (_, __) => const [], byNumber: (_) => null, nowPlaying: () => null, addressesOf: () async => const []);
    s.photos
      ..root = dir.path
      ..current = '2026-12-14 19-00'
      ..add(Uint8List.fromList([0xFF, 0xD8, 3, 0xFF, 0xD9]), singer: 'Ana', title: 'Boom Boom');
    await s.start(wanted: 0);
    addTearDown(s.stop);
    Future<HttpClientResponse> get(String path) async => (await client.getUrl(Uri.parse('http://127.0.0.1:${s.port}/api/$path&r=${s.room}'))).close();
    Future<Map<String, dynamic>> json(String path) async => jsonDecode(await (await get(path)).transform(utf8.decoder).join()) as Map<String, dynamic>;
    final joinReq = await client.postUrl(Uri.parse('http://127.0.0.1:${s.port}/api/join?r=${s.room}'));
    joinReq.headers.contentType = ContentType.json;
    joinReq.write(jsonEncode({'name': 'Ben'}));
    final t = (jsonDecode(await (await joinReq.close()).transform(utf8.decoder).join()) as Map)['token'] as String;
    expect((await json('state?token=$t'))['photos'], isTrue);
    var list = await json('photos?token=$t');
    expect([for (final p in list['now'] as List) p['title']], ['Boom Boom']);
    expect(list.containsKey('earlier'), isFalse, reason: 'off at first');
    final id = (list['now'] as List).single['id'];
    final pic = await get('photo?token=$t&id=$id&dl=1');
    expect(pic.statusCode, 200);
    expect(pic.headers.contentType?.mimeType, 'image/jpeg');
    expect(pic.headers.value('content-disposition'), contains('Ana - Boom Boom.jpg'));
    expect(await pic.fold<List<int>>([], (a, b) => a..addAll(b)), [0xFF, 0xD8, 3, 0xFF, 0xD9]);
    expect((await get('photo?token=$t&f=${Uri.encodeQueryComponent('2026-12-01 20-00/2026-12-01 20-30-00 Ben - Waterloo.jpg')}')).statusCode, 404, reason: 'not allowed yet');
    rules.guestOldPhotos = true;
    list = await json('photos?token=$t');
    final earlier = list['earlier'] as List;
    expect(earlier.length, 1, reason: 'this party\'s own folder is not an earlier one');
    expect(earlier.single['photos'], [{'f': '2026-12-01 20-00/2026-12-01 20-30-00 Ben - Waterloo.jpg', 'title': 'Ben - Waterloo'}]);
    expect((await get('photo?token=$t&f=${Uri.encodeQueryComponent('2026-12-01 20-00/2026-12-01 20-30-00 Ben - Waterloo.jpg')}')).statusCode, 200);
    expect((await get('photo?token=$t&f=${Uri.encodeQueryComponent('../secret.jpg')}')).statusCode, 404);
    expect((await get('photo?token=nobody&id=$id')).statusCode, 401);
  });

  test('the host edits a playlist: rename, songs up, down, out and in, save as new, delete', () async {
    SharedPreferences.setMockInitialValues({});
    final k = server.hostKey;
    final lists = KaraokePlaylists();
    await lists.load();
    final friday = (await lists.create('Friday', ['pack:000021', 'pack:000022', 'pack:000023']))!;
    server.playlists = lists;
    var (code, j) = await call('hlist?k=$k', body: {'id': friday.id});
    expect(code, 200);
    expect([for (final s in (j['open'] as Map)['songs'] as List) s['title']], ['Waterloo', 'Dancing Queen', 'Fernando']);
    (code, j) = await call('hlistrename?k=$k', body: {'id': friday.id, 'name': 'Saturday'});
    expect(lists.byId(friday.id)!.name, 'Saturday');
    expect((j['open'] as Map)['name'], 'Saturday');
    expect((await call('hlistrename?k=$k', body: {'id': friday.id, 'name': ' '})).$1, 400);
    await call('hlistmove?k=$k', body: {'id': friday.id, 'index': 2, 'dir': -1});
    expect(lists.byId(friday.id)!.songs, ['pack:000021', 'pack:000023', 'pack:000022']);
    await call('hlistmove?k=$k', body: {'id': friday.id, 'index': 0, 'dir': 1});
    expect(lists.byId(friday.id)!.songs, ['pack:000023', 'pack:000021', 'pack:000022']);
    expect((await call('hlistmove?k=$k', body: {'id': friday.id, 'index': 0, 'dir': -1})).$1, 409);
    await call('hlistremove?k=$k', body: {'id': friday.id, 'index': 1});
    expect(lists.byId(friday.id)!.songs, ['pack:000023', 'pack:000022']);
    expect((await call('hlistadd?k=$k', body: {'id': friday.id, 'number': 1})).$1, 200);
    expect(lists.byId(friday.id)!.songs.last, 'pack:000001');
    expect((await call('hlistadd?k=$k', body: {'id': friday.id, 'number': 1})).$1, 409, reason: 'in it already');
    (code, j) = await call('hlistcopy?k=$k', body: {'id': friday.id, 'name': 'Saturday too'});
    final copy = lists.lists.firstWhere((l) => l.name == 'Saturday too');
    expect(copy.songs, lists.byId(friday.id)!.songs);
    expect((j['open'] as Map)['id'], copy.id, reason: 'the copy is the one open now');
    (code, j) = await call('hlistdelete?k=$k', body: {'id': friday.id});
    expect(lists.byId(friday.id), isNull);
    expect(j.containsKey('open'), isFalse);
    expect((await call('hlist?k=$k', body: {'id': friday.id})).$1, 404);
    expect((await call('hlist?k=nope', body: {'id': copy.id})).$1, 403);
  });
}

