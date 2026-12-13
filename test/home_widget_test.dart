import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/player/audio/player_audio_handler.dart';
import 'package:remote_tunes/features/player/queue_playback_engine.dart';

import 'audio_handler_test.dart' show song;
import 'helpers/fake_audio_backend.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the home-screen widget is told the song, whether it plays, and its cover; and when nothing plays', () async {
    final told = <Map<Object?, Object?>>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('remotetunes/widget'), (call) async {
      if (call.method == 'show') told.add(call.arguments as Map<Object?, Object?>);
      return null;
    });
    final engine = QueuePlaybackEngine(backend: FakeAudioBackend(), fileExists: (_) => true);
    final handler = RemoteTunesAudioHandler()..attach(engine);
    await engine.playSongs([song(1), song(2)]);
    await settle();
    expect(told.last, {'title': 'Song 1', 'artist': 'Artist', 'playing': true, 'art': '/art/1.jpg'});
    await engine.pause();
    await settle();
    expect(told.last['playing'], isFalse);
    final before = told.length;
    handler.detach();
    expect(told.length, before + 1);
    expect(told.last['title'], '');
    await engine.dispose();
  });
}
