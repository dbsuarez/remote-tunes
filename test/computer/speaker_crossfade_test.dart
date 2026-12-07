import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/tv/tv_protocol.dart';
import 'package:remote_tunes/web/studio/browser_audio.dart';
import 'package:remote_tunes/web/studio/phone_follow.dart';
import 'package:web_socket_channel/io.dart';

import '../web/cloud_studio_test.dart' show FakeAudio;
import 'follow_phone_test.dart' show until;

/// The computer as the phone's speaker, told by a pretend phone what to sound.
void main() {
  late HttpServer server;
  late List<FakeAudio> made;
  late PhoneSpeaker speaker;
  WebSocket? phone;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) async => phone = await WebSocketTransformer.upgrade(r));
    made = [];
    speaker = PhoneSpeaker(
      open: () => IOWebSocketChannel.connect('ws://127.0.0.1:${server.port}'),
      audio: CrossfadeAudio(() {
        final a = FakeAudio();
        made.add(a);
        return a;
      }),
      fileUrl: (path) => path,
    )..start();
    await until(() => phone != null, 'connected');
  });

  tearDown(() async {
    await speaker.stop();
    await phone?.close();
    phone = null;
    await server.close(force: true);
  });

  void say(String kind, Map<String, Object?> data) => phone!.add(tvEncode(kind, data));
  Future<void> rest() => Future<void>.delayed(const Duration(milliseconds: 150));

  /// Song one is playing; it fades into two from 190 s, over a fifth of a second.
  Future<void> playingOne() async {
    say(TvTo.cast, {'path': 'one', 'positionMs': 5000, 'playing': true, 'volume': 1.0, 'speed': 1.0, 'fadeAtMs': 190000, 'fadeOverMs': 200});
    say(TvTo.castNext, {'path': 'two'});
    await until(() => made.first.calls.contains('play'), 'playing');
    await rest();
  }

  test('the phone fading into a song (Next) fades here too', () async {
    await playingOne();
    say(TvTo.cast, {'path': 'three', 'positionMs': 0, 'playing': true, 'volume': 1.0, 'speed': 1.0, 'fadeMs': 200});
    await until(() => made.length == 2 && made[1].url == 'three', 'the second player takes it');
    await until(() => made[0].calls.last == 'pause', 'and the old one stops when the fade is over');
  });

  test('a song changed without a fade stays on one player', () async {
    await playingOne();
    say(TvTo.cast, {'path': 'three', 'positionMs': 0, 'playing': true, 'volume': 1.0, 'speed': 1.0});
    await until(() => made.first.url == 'three', 'loaded');
    expect(made, hasLength(1));
  });

  test('at the end it fades by itself, and the phone catching up does not start the song again', () async {
    await playingOne();
    made.first.at(191);
    await until(() => made.length == 2 && made[1].calls.contains('play'), 'faded ahead');
    expect(made[1].url, 'two');
    // The phone is still on the old song for a moment.
    made[1].calls.clear();
    say(TvTo.castState, {'positionMs': 192000, 'playing': true, 'volume': 1.0, 'speed': 1.0, 'fadeAtMs': 190000, 'fadeOverMs': 200});
    await rest();
    expect(made[1].calls.where((c) => c.startsWith('seek')), isEmpty);
    made[1].at(1);
    say(TvTo.cast, {'path': 'two', 'positionMs': 1000, 'playing': true, 'volume': 1.0, 'speed': 1.0});
    await rest();
    expect(made[1].calls.where((c) => c.startsWith('source') || c.startsWith('seek')), isEmpty);
    expect(made, hasLength(2));
  });

  test('after fading ahead, a phone that went back in the song is followed back', () async {
    await playingOne();
    made.first.at(191);
    await until(() => made.length == 2 && made[1].calls.contains('play'), 'faded ahead');
    say(TvTo.castState, {'positionMs': 30000, 'playing': true, 'volume': 1.0, 'speed': 1.0, 'fadeAtMs': 190000, 'fadeOverMs': 200});
    await until(() => made[1].url == 'one' && made[1].calls.contains('seek 30'), 'back to the song the phone has');
  });

  test('paused on the phone just then: back to its song, paused', () async {
    await playingOne();
    made.first.at(191);
    await until(() => made.length == 2 && made[1].calls.contains('play'), 'faded ahead');
    made[1].calls.clear();
    say(TvTo.castState, {'positionMs': 192000, 'playing': false, 'volume': 1.0, 'speed': 1.0});
    await until(() => made[1].url == 'one' && made[1].calls.contains('pause'), 'paused on the old song');
    expect(made[1].calls, isNot(contains('play')));
  });
}
