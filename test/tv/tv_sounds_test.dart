import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/core/keep_alive.dart';
import 'package:remote_tunes/features/tv/tv_karaoke_engine.dart';
import 'package:remote_tunes/features/tv/tv_link.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A TV that says just what it is told to say.
class _Tv {
  late HttpServer _http;
  final _sockets = <WebSocket>[];
  final heard = <Map<String, dynamic>>[];
  bool sounds = true;
  void Function(Map<String, dynamic> m)? on;

  Future<int> start() async {
    _http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _http.listen((r) async {
      final s = await WebSocketTransformer.upgrade(r);
      _sockets.add(s);
      s.listen((f) {
        final m = jsonDecode(f as String) as Map<String, dynamic>;
        if (m['t'] == 'hello') return say('welcome', {'token': 'x', 'tv': 'TV', 'holds': true, if (sounds) 'sounds': true});
        heard.add(m);
        on?.call(m);
      });
    });
    return _http.port;
  }

  void say(String t, [Map<String, Object?> more = const {}]) => _sockets.last.add(jsonEncode({'t': t, ...more}));
  void state({bool done = false, bool playing = false, int tick = 0}) => say('state', {'done': done, 'playing': playing, 'tick': tick, 'total': 1000});

  Future<void> stop() async {
    for (final s in _sockets) {
      await s.close();
    }
    await _http.close(force: true);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Tv tv;

  Future<void> rest([int ms = 100]) => Future<void>.delayed(Duration(milliseconds: ms));

  Future<TvKaraokeEngine> phone() async {
    final port = await tv.start();
    final p = TvKaraokeEngine(await TvLink.connect('127.0.0.1', port, phoneName: 'Phone', pin: '1'));
    addTearDown(() async {
      await p.release();
      await tv.stop();
    });
    return p;
  }

  setUp(() {
    HttpOverrides.global = null;
    TvLink.keepAlive = const NoKeepAlive();
    SharedPreferences.setMockInitialValues({});
    tv = _Tv();
  });

  test('what the TV still says of the song before is not taken for the end of the new one', () async {
    final p = await phone();
    tv.on = (m) {
      if (m['t'] != 'load') return;
      tv.state(done: true, tick: 1000);
      tv.say('loaded');
      tv.state(done: true, tick: 1000);
    };
    await p.load(Uint8List.fromList([1]));
    await p.play();
    expect((await p.state()).done, isFalse);
    await rest();
    expect((await p.state()).done, isFalse);
    expect((await p.state()).tick, 0);

    tv.state(playing: true, tick: 5);
    await rest();
    expect((await p.state()).tick, 5);
    tv.state(done: true, tick: 1000);
    await rest();
    expect((await p.state()).done, isTrue, reason: 'now it is its own end');
  });

  test('the TV says the announcement and plays the sound, from the phone; one that has no voice leaves it to the phone', () async {
    final p = await phone();
    expect(p.makesSounds, isTrue);
    final dir = await Directory.systemTemp.createTemp('sound');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/drum.mp3')..writeAsBytesSync([1, 2, 3, 4]);
    await p.playSound(file.path);
    p.say('Next up: Ana');
    p.hush();
    await rest();
    final sound = tv.heard.firstWhere((m) => m['t'] == 'sound');
    final reply = await (await HttpClient().getUrl(Uri.parse('http://127.0.0.1:${sound['port']}${sound['path']}?k=${sound['key']}'))).close();
    expect(reply.statusCode, 200);
    expect(reply.headers.contentType?.mimeType, startsWith('audio/'));
    expect(tv.heard.firstWhere((m) => m['t'] == 'say')['text'], 'Next up: Ana');
    expect(tv.heard.last['t'], 'hush');

    final unsaid = p.unsaid.first;
    tv.say('unsaid', {'text': 'Next up: Ana'});
    expect(await unsaid, 'Next up: Ana');
  });

  test('a TV with an older version makes no sounds of its own', () async {
    tv.sounds = false;
    expect((await phone()).makesSounds, isFalse);
  });
}
