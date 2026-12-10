import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/core/keep_alive.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';
import 'package:remote_tunes/features/tv/tv_display_server.dart';
import 'package:remote_tunes/features/tv/tv_karaoke_engine.dart';
import 'package:remote_tunes/features/tv/tv_link.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../karaoke/karaoke_session_test.dart' show FakeKaraokeEngine, song;

/// The network between the phone and the TV, which can be cut.
class _Network {
  _Network(this.target);
  final int target;
  late ServerSocket _server;
  final _sockets = <Socket>[];
  bool down = false;

  /// What the phone sends is lost, and it does not know.
  bool mute = false;

  int get port => _server.port;

  Future<void> start() async {
    _server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((from) async {
      if (down) {
        from.destroy();
        return;
      }
      final to = await Socket.connect(InternetAddress.loopbackIPv4, target);
      _sockets.addAll([from, to]);
      from.listen((d) {
        if (!mute) to.add(d);
      }, onError: (_) {}, onDone: to.destroy);
      to.listen(from.add, onError: (_) {}, onDone: from.destroy);
    });
  }

  /// Every connection breaks, with no goodbye from either side.
  void cut() {
    for (final s in _sockets) {
      s.destroy();
    }
    _sockets.clear();
  }

  Future<void> close() async {
    cut();
    await _server.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeKaraokeEngine tvEngine;
  late TvDisplayServer tv;
  late _Network net;
  final phones = <TvKaraokeEngine>[];

  Future<void> until(bool Function() ok, String what) async {
    for (var i = 0; i < 200 && !ok(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(ok(), isTrue, reason: what);
  }

  Future<void> rest([int ms = 200]) => Future<void>.delayed(Duration(milliseconds: ms));

  Future<void> open({Duration holdFor = const Duration(seconds: 5)}) async {
    tv = TvDisplayServer(
      engine: tvEngine,
      store: SoundfontStore(folder: () async => throw UnimplementedError()),
      name: 'Living room',
      newPin: () => '1234',
      pollEvery: const Duration(milliseconds: 20),
      holdFor: holdFor,
    );
    net = _Network(await tv.start(port: 0));
    await net.start();
  }

  Future<TvKaraokeEngine> phone({Duration giveUpAfter = const Duration(seconds: 5), Duration retryEvery = const Duration(milliseconds: 50), String name = 'Phone'}) async {
    final p = TvKaraokeEngine(await TvLink.connect('127.0.0.1', net.port, phoneName: name, pin: '1234', retryEvery: retryEvery, giveUpAfter: giveUpAfter));
    phones.add(p);
    await p.prepare(SoundfontChoice.bundled);
    return p;
  }

  setUp(() {
    HttpOverrides.global = null;
    TvLink.keepAlive = const NoKeepAlive();
    SharedPreferences.setMockInitialValues({});
    tvEngine = FakeKaraokeEngine()..tick = 0;
  });

  tearDown(() async {
    for (final p in phones) {
      await p.release();
    }
    phones.clear();
    await net.close();
    await tv.stop();
  });

  int loads() => tvEngine.calls.where((c) => c.startsWith('load')).length;

  test('a short break: the TV plays on, the phone comes back by itself, nothing starts over', () async {
    await open();
    final p = await phone();
    await p.load(song().bytes);
    await p.play();
    await until(() => tvEngine.playing, 'playing');
    final before = loads();

    net.down = true;
    net.cut();
    await until(() => tv.display.away, 'the TV notices');
    expect(tv.display.phone, 'Phone', reason: 'not back to the waiting page');
    expect(tv.display.file, isNotNull);
    expect(tvEngine.playing, isTrue);
    expect(p.isLost, isFalse);

    // Paused on the phone while it cannot be heard: told once they meet again.
    await p.pause();
    net.down = false;
    await until(() => !tv.display.away && !tvEngine.playing, 'back, and paused');
    expect(loads(), before, reason: 'the TV still had the song');
    expect(p.isLost, isFalse);

    await p.play();
    await until(() => tvEngine.playing, 'the buttons work again');
  });

  test('too long a break: the TV goes to its waiting page and the phone gives up', () async {
    await open(holdFor: const Duration(milliseconds: 300));
    final p = await phone(giveUpAfter: const Duration(milliseconds: 600));
    await p.load(song().bytes);
    await p.play();
    net.down = true;
    net.cut();
    await until(() => tv.display.phone == null, 'the waiting page');
    expect(tv.display.file, isNull);
    expect(tvEngine.playing, isFalse);
    await p.lost.timeout(const Duration(seconds: 5));
  });

  test('back after the TV gave up waiting: the song is sent again, from where it was', () async {
    await open(holdFor: const Duration(milliseconds: 100));
    final p = await phone();
    await p.load(song().bytes);
    await p.play();
    await until(() => tvEngine.playing, 'playing');
    tvEngine.tick = 480;
    for (var i = 0; i < 100 && (await p.state()).tick != 480; i++) {
      await rest(20);
    }
    final before = loads();
    net.down = true;
    net.cut();
    await until(() => tv.display.file == null, 'the TV let the song go');
    tvEngine.calls.clear();
    net.down = false;
    await until(() => tv.display.file != null && tvEngine.playing, 'sent again and playing');
    expect(tvEngine.calls, contains('seek 480'));
    expect(before, 1);
  });

  test('a locked phone is given more time than one that is looked at', () async {
    await open();
    TvLink.inView = () => false;
    addTearDown(() => TvLink.inView = () => true);
    final p = await phone(giveUpAfter: const Duration(milliseconds: 200));
    await p.load(song().bytes);
    net.down = true;
    net.cut();
    await rest(800);
    expect(p.isLost, isFalse);
    net.down = false;
    await until(() => !tv.display.away, 'back');
    expect(p.isLost, isFalse);
  });

  test('a song sent into a line that was already dead is sent again', () async {
    await open();
    final p = await phone();
    await p.load(song().bytes);
    net.mute = true;
    p.link.send('load', {'bytes': 'bG9zdA=='});
    await rest(100);
    final before = loads();
    net.mute = false;
    net.cut();
    await until(() => loads() > before, 'sent again');
    expect(p.isLost, isFalse);
  });

  test('Back on the TV is a goodbye: the phone does not take the TV again', () async {
    await open();
    final p = await phone();
    await tv.disconnect();
    await p.lost.timeout(const Duration(seconds: 2));
    await rest(400);
    expect(tv.display.phone, isNull);
  });

  test('another phone takes the TV: the first is told, and the two do not fight over it', () async {
    await open();
    final first = await phone(name: 'First');
    final second = await phone(name: 'Second');
    await first.lost.timeout(const Duration(seconds: 2));
    await rest(400);
    expect(tv.display.phone, 'Second');
    expect(second.isLost, isFalse);
  });
}
