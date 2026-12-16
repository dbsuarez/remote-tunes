import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_engine.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';
import 'package:remote_tunes/features/tv/tv_display_server.dart';
import 'package:remote_tunes/features/tv/tv_karaoke_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../karaoke/karaoke_session_test.dart' show FakeKaraokeEngine, song;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeKaraokeEngine tvEngine;
  late TvDisplayServer server;
  late int port;
  final phones = <TvKaraokeEngine>[];

  Future<TvKaraokeEngine> phone({String? pin, String? token, String name = 'Phone'}) async {
    final e = await TvKaraokeEngine.connect('127.0.0.1', port, phoneName: name, pin: pin, token: token);
    phones.add(e);
    return e;
  }

  Future<void> until(bool Function() ok) async {
    for (var i = 0; i < 100 && !ok(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(ok(), isTrue);
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tvEngine = FakeKaraokeEngine()..tick = 0;
    var n = 0;
    server = TvDisplayServer(
      engine: tvEngine,
      store: SoundfontStore(folder: () async => throw UnimplementedError()),
      name: 'Living room',
      newPin: () => ['1234', '5555', '6666'][n++ % 3],
      wrongWait: Duration.zero,
      pollEvery: const Duration(milliseconds: 20),
    );
    port = await server.start(port: 0);
  });

  tearDown(() async {
    for (final p in phones) {
      await p.release();
    }
    phones.clear();
    await server.stop();
  });

  test('play waits while the TV\'s own voice says "Next up" (Android keeps the music down while it talks), then a moment more', () async {
    await server.stop();
    final talking = Completer<bool>();
    server = TvDisplayServer(
      engine: tvEngine,
      store: SoundfontStore(folder: () async => throw UnimplementedError()),
      name: 'Living room',
      newPin: () => '1234',
      voiceDone: () => talking.future,
      pollEvery: const Duration(milliseconds: 20),
    );
    port = await server.start(port: 0);
    final p = await phone(pin: '1234');
    unawaited(p.play());
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(tvEngine.calls, isNot(contains('play')));
    talking.complete(true);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(tvEngine.calls, isNot(contains('play')), reason: 'a moment for the music to come back up');
    await until(() => tvEngine.calls.contains('play'));
  });

  test('the right four digits let the phone in; it gets a token for the next time', () async {
    final p = await phone(pin: '1234');
    expect(p.tv, 'Living room');
    expect(p.token, isNotEmpty);
    await until(() => server.display.phone == 'Phone');
    final again = await phone(token: p.token, name: 'Phone 2');
    expect(again.tv, 'Living room');
    await until(() => server.display.phone == 'Phone 2');
  });

  test('a wrong code is refused with a reason, and five wrong ones change the code', () async {
    for (var i = 0; i < 5; i++) {
      await expectLater(TvKaraokeEngine.connect('127.0.0.1', port, phoneName: 'x', pin: '0000'), throwsA(isA<KaraokeException>()));
    }
    expect(server.pin, '5555');
    await expectLater(TvKaraokeEngine.connect('127.0.0.1', port, phoneName: 'x', pin: '1234'), throwsA(isA<KaraokeException>()));
  });

  test('after three wrong codes not even the right one is taken for a moment', () async {
    server.wrongWait = const Duration(seconds: 1);
    for (var i = 0; i < 3; i++) {
      await expectLater(TvKaraokeEngine.connect('127.0.0.1', port, phoneName: 'x', pin: '0000'), throwsA(isA<KaraokeException>()));
    }
    await expectLater(phone(pin: '1234'), throwsA(isA<KaraokeException>().having((e) => e.message, 'why', contains('Wait'))));
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    expect((await phone(pin: '1234')).tv, 'Living room');
  });

  test('the sounds are got ready ahead (the party starts it); a song that comes meanwhile waits for them, and the TV says so', () async {
    final hold = tvEngine.holdPrepare = Completer<void>();
    final ready = server.readySounds();
    await until(() => server.display.loadingSounds);
    final p = await phone(pin: '1234');
    final loading = p.load(song().bytes);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(tvEngine.loaded, isNull, reason: 'the song waits for the sounds');
    expect(tvEngine.calls.where((c) => c.startsWith('prepare')).length, 1, reason: 'they are not loaded twice at once');
    hold.complete();
    await ready;
    await loading;
    expect(tvEngine.loaded, isNotNull);
    expect(server.display.loadingSounds, isFalse);
  });

  test('a song waits as long as the TV says it is still getting the sounds ready (35 s on a Mi Box), not 30 s', () async {
    server.stillLoadingEvery = const Duration(milliseconds: 100);
    final hold = tvEngine.holdPrepare = Completer<void>();
    final p = await phone(pin: '1234');
    p.answerWait = const Duration(milliseconds: 300);
    final loading = p.load(song().bytes);
    await Future<void>.delayed(const Duration(milliseconds: 900));
    hold.complete();
    await loading;
    expect(tvEngine.loaded, isNotNull);
  });

  test('a TV that says nothing is still given up on', () async {
    tvEngine.holdPrepare = Completer<void>();
    server.stillLoadingEvery = const Duration(hours: 1);
    final p = await phone(pin: '1234');
    p.answerWait = const Duration(milliseconds: 300);
    await expectLater(p.load(song().bytes), throwsA(isA<KaraokeException>()));
  });

  test('the melody level goes to the TV by itself, not the song again (no gap in the music)', () async {
    final p = await phone(pin: '1234');
    await p.prepare(SoundfontChoice.bundled);
    await p.load(song().bytes);
    tvEngine.calls.clear();
    await p.setChannelLevel({1, 4}, 25);
    await until(() => tvEngine.levels.isNotEmpty);
    expect(tvEngine.levels, {1: 25, 4: 25});
    expect(tvEngine.calls, isNot(contains('load')));
  });

  test('sounds that are ready at once show nothing', () async {
    await server.readySounds();
    expect(server.display.loadingSounds, isFalse);
  });

  test('the song is sent, played and moved on the TV; the phone reads where the TV is', () async {
    final p = await phone(pin: '1234');
    await p.prepare(SoundfontChoice.bundled);
    await p.load(song().bytes);
    expect(tvEngine.loaded, isNotNull);
    expect(server.display.file, isNotNull);
    await p.setGain(2);
    await p.setTempo(1.5);
    await p.play();
    await until(() => tvEngine.playing);
    tvEngine.tick = 200;
    await until(() => server.display.tick == 200);
    await until(() => true);
    for (var i = 0; i < 50 && (await p.state()).tick != 200; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    final s = await p.state();
    expect(s.tick, 200);
    expect(s.playing, isTrue);
    expect(server.display.position.value, greaterThan(0));
    await p.seek(100);
    await until(() => tvEngine.calls.contains('seek 100'));
    await p.pause();
    await until(() => !tvEngine.playing);
  });

  test('when the phone goes away the TV stops and goes back to the waiting page', () async {
    final p = await phone(pin: '1234');
    await p.load(song().bytes);
    await p.play();
    await until(() => tvEngine.playing);
    await p.release();
    await until(() => server.display.phone == null);
    expect(server.display.file, isNull);
    expect(tvEngine.playing, isFalse);
  });

  test('when the person on the TV goes back, the phone is told', () async {
    final p = await phone(pin: '1234');
    await server.disconnect();
    await p.lost.timeout(const Duration(seconds: 3));
    expect(p.isLost, isTrue);
    await expectLater(p.load(song().bytes), throwsA(isA<KaraokeException>()));
  });

  test('a file that is not a song is refused with a reason, and the TV goes on', () async {
    final p = await phone(pin: '1234');
    await expectLater(p.load(Uint8List.fromList([1, 2, 3, 4])), throwsA(isA<KaraokeException>()));
    await p.load(song().bytes);
  });
}
