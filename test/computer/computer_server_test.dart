import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:remote_tunes/core/keep_alive.dart';
import 'package:remote_tunes/features/computer/computer_server.dart';
import 'package:remote_tunes/features/computer/computer_share.dart';
import 'package:remote_tunes/web/studio/phone_api.dart';

import 'fake_computer_library.dart';

/// A browser, as far as this server is concerned: it keeps the cookie.
class _Browser extends http.BaseClient {
  final _inner = http.Client();
  String? cookie;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (cookie != null) request.headers['cookie'] = cookie!;
    final response = await _inner.send(request);
    final set = response.headers['set-cookie'];
    if (set != null) cookie = set.split(';').first;
    return response;
  }
}

void main() {
  late Directory dir;
  late ComputerServer server;
  late _Browser browser;
  late PhoneApi api;
  var codes = 0;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('computer');
    final audio = File('${dir.path}/song.mp3')..writeAsBytesSync(List<int>.generate(100, (i) => i));
    server = ComputerServer(
      library: FakeComputerLibrary(audio),
      web: MapWebFiles({'index.html': '<html>the player</html>', 'main.dart.js': '// code'}),
      name: 'My phone',
      wantedPort: 0,
      onCode: () => codes++,
    );
    await server.start();
    browser = _Browser();
    api = PhoneApi('http://127.0.0.1:${server.port}', client: browser);
  });

  tearDown(() async {
    await server.stop();
    await dir.delete(recursive: true);
  });

  Future<http.Response> get(String path, {Map<String, String>? headers}) => browser.get(Uri.parse('${api.origin}/$path'), headers: headers);

  test('the web player is handed to anyone, the music to nobody without the digits', () async {
    expect((await get('')).body, contains('the player'));
    expect((await get('main.dart.js')).headers['content-type'], startsWith('text/javascript'));
    expect((await get('nothing.js')).statusCode, 404);
    for (final path in ['phone/library', 'phone/audio/11', 'phone/art/11', 'phone/lyrics/11']) {
      expect((await get(path)).statusCode, 401, reason: path);
    }
    final hello = await api.hello();
    expect(hello?.name, 'My phone');
    expect(hello?.paired, isFalse);
    expect(await api.library(), isNull);
  });

  test('with the digits: the songs, the playlists, the files, the covers and the words', () async {
    expect(await api.pair(server.code), isNull);
    expect((await api.hello())?.paired, isTrue);
    final catalog = (await api.library())!;
    expect(catalog.songs.map((s) => s.title), ['Alpha', 'Beta'], reason: 'the song whose file is gone is left out');
    expect(catalog.songs.first.audioKey, 'audio/11');
    expect(catalog.songs.first.durationSeconds, 2);
    expect(catalog.songsOfPlaylist(catalog.playlists.single).map((s) => s.title), ['Beta', 'Alpha']);
    final whole = await get('phone/audio/11');
    expect(whole.bodyBytes.length, 100);
    expect(whole.headers['content-type'], 'audio/mpeg');
    final part = await get('phone/audio/11', headers: {'range': 'bytes=10-19'});
    expect(part.statusCode, 206);
    expect(part.bodyBytes, List<int>.generate(10, (i) => i + 10));
    expect((await get('phone/art/11')).headers['content-type'], 'image/png');
    expect((await get('phone/art/12')).statusCode, 404);
    expect((await get('phone/audio/999')).statusCode, 404);
    expect((await api.lyrics('11')).plain, 'la la');
  });

  test('wrong digits are refused, and after five of them they change', () async {
    final first = server.code;
    final wrong = first == '000000' ? '111111' : '000000';
    for (var i = 0; i < ComputerServer.maxTries; i++) {
      expect(await api.pair(wrong), isNotNull);
    }
    expect(server.code, isNot(first));
    expect(codes, 1);
    expect(await api.pair(first), isNotNull, reason: 'the old digits no longer work');
    expect(await api.pair(server.code), isNull);
  });

  test('a made-up cookie opens nothing', () async {
    final r = await http.get(Uri.parse('${api.origin}/phone/library'), headers: {'cookie': 'rt_key=guess'});
    expect(r.statusCode, 401);
    expect(jsonDecode(r.body)['error'], isNotEmpty);
  });

  group('switching it on and off', () {
    ComputerShare share({List<String> addresses = const ['192.168.1.9'], WebFiles? web}) => ComputerShare(
          keepAlive: const NoKeepAlive(),
          addressesOf: () async => addresses,
          web: () async => web,
          port: 0,
        );

    test('shows the address and the digits, and goes away when stopped', () async {
      final s = share(web: MapWebFiles({'index.html': 'x'}));
      await s.start(FakeComputerLibrary(File('${dir.path}/song.mp3')), 'Phone');
      expect(s.isOn, isTrue);
      expect(s.addresses.single, startsWith('http://192.168.1.9:'));
      expect(s.code, hasLength(6));
      await s.stop();
      expect(s.isOn, isFalse);
      expect(s.addresses, isEmpty);
    });

    test('says why when there is no network or no web player', () async {
      final noNet = share(addresses: const [], web: MapWebFiles({}));
      await noNet.start(FakeComputerLibrary(File('x')), 'Phone');
      expect(noNet.isOn, isFalse);
      expect(noNet.problem, contains('Wi-Fi'));
      final noPage = share();
      await noPage.start(FakeComputerLibrary(File('x')), 'Phone');
      expect(noPage.problem, contains('without the web player'));
    });
  });
}
