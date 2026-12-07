import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:remote_tunes/core/keep_alive.dart';
import 'package:remote_tunes/core/protocol/protocol.dart';
import 'package:remote_tunes/features/computer/computer_share.dart';
import 'package:remote_tunes/features/controller/controller_client.dart';
import 'package:remote_tunes/features/player/queue_playback_engine.dart';
import 'package:remote_tunes/web/studio/phone_api.dart';
import 'package:remote_tunes/web/studio/phone_follow.dart';
import 'package:web_socket_channel/io.dart';

import '../helpers/fake_audio_backend.dart';
import '../web/cloud_studio_test.dart' show FakeAudio;
import 'fake_computer_library.dart';

/// A browser: it keeps the cookie, and sends it with web sockets too.
class _Browser extends http.BaseClient {
  final _inner = http.Client();
  String cookie = '';

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    request.headers['cookie'] = cookie;
    final response = await _inner.send(request);
    final set = response.headers['set-cookie'];
    if (set != null) cookie = set.split(';').first;
    return response;
  }
}

Future<void> until(bool Function() done, String what) async {
  for (var i = 0; i < 300; i++) {
    if (done()) return;
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  fail('Never happened: $what');
}

void main() {
  late Directory dir;
  late FakeAudioBackend phone;
  late QueuePlaybackEngine engine;
  late ComputerShare share;
  late _Browser browser;
  late PhoneApi api;
  final open = <FollowPhone>[];

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('follow');
    final file = File('${dir.path}/song.mp3')..writeAsBytesSync([1, 2, 3]);
    final library = FakeComputerLibrary(file);
    phone = FakeAudioBackend();
    engine = QueuePlaybackEngine(backend: phone, fileExists: (_) => true);
    share = ComputerShare(keepAlive: const NoKeepAlive(), addressesOf: () async => ['127.0.0.1'], web: () async => MapWebFiles({'index.html': 'x'}), port: 0);
    await share.start(library, 'Phone', engine: engine);
    browser = _Browser();
    api = PhoneApi(share.addresses.single, client: browser);
    expect(await api.pair(share.code), isNull);
    await engine.playSongs([library.song(11), library.song(12)]);
  });

  tearDown(() async {
    for (final f in open) {
      await f.dispose();
    }
    open.clear();
    await share.stop();
    await dir.delete(recursive: true);
  });

  Future<(FollowPhone, FakeAudio)> follow() async {
    final audio = FakeAudio();
    final f = FollowPhone(
      api: api,
      audio: audio,
      socket: (uri) => IOWebSocketChannel.connect(uri, headers: {'cookie': browser.cookie}),
      retry: const Duration(seconds: 30),
    );
    open.add(f);
    await f.start();
    await until(() => f.client.current.status == ControllerStatus.connected && audio.calls.contains('play'), 'the computer plays');
    return (f, audio);
  }

  test('the computer sounds what the phone plays, silently on the phone, and both control it', () async {
    final (computer, audio) = await follow();
    expect(audio.url, '${api.base}/audio/11');
    expect(share.following, isTrue);
    expect(phone.volume, 0, reason: 'the phone is silent');
    expect(phone.playing, isTrue);
    await until(() => computer.client.current.playback.title == 'Alpha', 'the computer is told what plays');

    // Skipped from the computer: the phone moves, and so does the sound.
    await computer.client.sendCommand(RemoteActions.next);
    await until(() => audio.url == '${api.base}/audio/12', 'the next song is sounded');
    expect(engine.state.title, 'Beta');

    // Paused and made quieter on the phone.
    audio.calls.clear();
    await engine.pause();
    await until(() => audio.calls.contains('pause'), 'the computer pauses');
    await engine.setVolume(0.3);
    await until(() => audio.calls.contains('volume 0.30'), 'the computer follows the volume');
    expect(phone.volume, 0);
  });

  test('when the computer goes, the phone pauses instead of sounding out', () async {
    final (computer, _) = await follow();
    open.remove(computer);
    await computer.dispose();
    await until(() => !share.following && !phone.playing, 'the phone pauses');
    await until(() => phone.volume > 0, 'the phone has its sound back');
    expect(engine.state.isPlaying, isFalse);
  });

  test('a second computer takes over and the music goes on', () async {
    final (first, firstAudio) = await follow();
    firstAudio.calls.clear();
    final (_, secondAudio) = await follow();
    await until(() => firstAudio.calls.contains('pause'), 'the first falls silent');
    expect(secondAudio.url, '${api.base}/audio/11');
    expect(engine.state.isPlaying, isTrue);
    expect(phone.volume, 0);
    open.remove(first);
    await first.dispose();
    expect(share.following, isTrue);
  });

  test('the computer can hand the sound back, and the phone plays on', () async {
    final (computer, _) = await follow();
    await until(() => share.following, 'followed');
    await computer.handBack();
    await until(() => !share.following, 'let go');
    expect(phone.playing, isTrue);
  });

  test('taken back on the phone: it plays on there, and that computer does not grab it again', () async {
    final audio = FakeAudio();
    var told = 0;
    final computer = FollowPhone(
      api: api,
      audio: audio,
      socket: (uri) => IOWebSocketChannel.connect(uri, headers: {'cookie': browser.cookie}),
      retry: const Duration(milliseconds: 50),
      onTakenBack: () => told++,
    );
    open.add(computer);
    await computer.start();
    await until(() => share.following && audio.calls.contains('play'), 'followed');
    audio.calls.clear();
    await share.takeBack();
    await until(() => told == 1 && audio.calls.contains('pause'), 'the computer is told and falls silent');
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(share.following, isFalse, reason: 'no retry');
    expect(share.isOn, isTrue, reason: 'it stays a remote, with the same digits');
    expect(engine.state.isPlaying, isTrue);
    expect(phone.volume, greaterThan(0));
  });

  test('a remote that asks gets the address and the digits, started only when the phone allows', () async {
    expect(await share.link(start: () async => fail('already on'), mayStart: false), {'addresses': share.addresses, 'code': share.code});
    await share.stop();
    await expectLater(share.link(start: () async => fail('not allowed'), mayStart: false), throwsA(anything));
    final after = await share.link(start: () => share.start(FakeComputerLibrary(File('${dir.path}/song.mp3')), 'Phone', engine: engine), mayStart: true);
    expect(after['code'], share.code);
    expect(share.isOn, isTrue);
  });

  test('stopping on the phone pauses the music', () async {
    await follow();
    await share.stop();
    expect(engine.state.isPlaying, isFalse);
    expect(phone.volume, greaterThan(0));
  });

  test('the sockets open only to a paired page of the phone itself', () async {
    for (final headers in [
      <String, dynamic>{},
      <String, dynamic>{'cookie': 'rt_key=guess'},
      <String, dynamic>{'cookie': browser.cookie, 'origin': 'http://somewhere.example'},
    ]) {
      for (final path in ['control', 'speaker']) {
        final channel = IOWebSocketChannel.connect(api.socket(path), headers: headers);
        await expectLater(channel.ready, throwsA(anything), reason: '$path $headers');
      }
    }
    expect(share.following, isFalse);
  });
}
