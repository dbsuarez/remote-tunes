import 'dart:math' as math;

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/core/models/enums.dart';
import 'package:remote_tunes/web/studio/browser_audio.dart';
import 'package:remote_tunes/web/studio/cloud_session.dart';

import 'cloud_studio_test.dart' show FakeAudio, catalog, config;

const _four = Duration(seconds: 4);

void main() {
  late List<FakeAudio> made;
  late CrossfadeAudio audio;

  /// Runs [body] with a clock that the test moves.
  void run(void Function(FakeAsync time) body) => fakeAsync((time) {
        final clock = time.getClock(DateTime(2026));
        made = [];
        audio = CrossfadeAudio(() {
          final a = FakeAudio();
          made.add(a);
          return a;
        }, now: clock.now);
        body(time);
        audio.dispose();
        time.flushMicrotasks();
      });

  double volumeOf(FakeAudio a) => double.parse(a.calls.lastWhere((c) => c.startsWith('volume ')).substring(7));

  void playingOne(FakeAsync time) {
    audio.setSource('one');
    audio.setVolume(0.8);
    audio.play();
    time.flushMicrotasks();
  }

  group('two players', () {
    test('the new song rises while the old one falls, and then the old one stops', () {
      run((time) {
        playingOne(time);
        expect(made, hasLength(1), reason: 'the second player is only made when it is needed');
        audio.fadeTo('two', _four);
        time.flushMicrotasks();
        expect(made[1].calls, containsAllInOrder(['volume 0.00', 'source two', 'play']));
        expect(made[0].calls, isNot(contains('pause')));
        time.elapse(const Duration(seconds: 2));
        // Half way: each at the same strength, neither silent nor full.
        expect(volumeOf(made[0]), closeTo(0.57, 0.03));
        expect(volumeOf(made[1]), closeTo(0.57, 0.03));
        time.elapse(const Duration(seconds: 3));
        expect(made[0].calls.last, 'pause');
        expect(volumeOf(made[1]), 0.8);
        // The next fade goes back to the first player.
        audio.fadeTo('three', _four);
        time.elapse(const Duration(seconds: 5));
        expect(made, hasLength(2));
        expect(made[0].url, 'three');
        expect(made[1].calls.last, 'pause');
      });
    });

    test('only the song that is coming in is listened to', () {
      run((time) {
        final heard = <int>[];
        var ends = 0;
        audio.position.listen((p) => heard.add(p.inSeconds));
        audio.completed.listen((_) => ends++);
        playingOne(time);
        audio.fadeTo('two', _four);
        time.flushMicrotasks();
        made[0].at(179);
        made[0].end();
        made[1].at(1);
        time.flushMicrotasks();
        expect(heard, [1]);
        expect(ends, 0);
      });
    });

    test('pause in the middle of a fade stops both, and play goes on with the new song alone', () {
      run((time) {
        playingOne(time);
        audio.fadeTo('two', _four);
        time.elapse(const Duration(seconds: 1));
        audio.pause();
        time.flushMicrotasks();
        expect(made[0].calls.last, 'pause');
        expect(made[1].calls.last, 'pause');
        expect(volumeOf(made[1]), 0.8);
        final calls = made[0].calls.length;
        time.elapse(_four);
        expect(made[0].calls, hasLength(calls), reason: 'the fade is over');
        audio.play();
        time.flushMicrotasks();
        expect(made[1].calls.last, 'play');
      });
    });

    test('pause while the new song is still loading: it does not start by itself', () {
      run((time) {
        playingOne(time);
        audio.fadeTo('two', _four);
        audio.pause();
        time.elapse(_four);
        expect(made[1].calls, isNot(contains('play')));
        expect(volumeOf(made[1]), 0.8);
      });
    });
  });

  group('playing on its own', () {
    late CloudPlayer player;

    void withPlayer(void Function(FakeAsync time) body, {Duration crossfade = _four}) => run((time) {
          player = CloudPlayer(config: config, catalog: catalog(), audio: audio, random: math.Random(1))..crossfade = crossfade;
          player.playSongs(player.catalog.songs);
          time.flushMicrotasks();
          body(time);
          player.dispose();
        });

    /// The player in use says it is [seconds] into a song of three minutes.
    void at(FakeAsync time, FakeAudio a, int seconds) {
      a.length(180);
      a.at(seconds);
      time.flushMicrotasks();
    }

    test('Next fades into the next song', () {
      withPlayer((time) {
        player.next();
        time.elapse(const Duration(seconds: 5));
        expect(made, hasLength(2));
        expect(made[1].url, 'https://cdn.example.com/songs/b.mp3');
        expect(player.current!.title, 'Bravo');
      });
    });

    test('with crossfade off, one player does it all', () {
      withPlayer((time) {
        player.next();
        time.elapse(const Duration(seconds: 5));
        expect(made, hasLength(1));
        expect(made[0].url, 'https://cdn.example.com/songs/b.mp3');
      }, crossfade: Duration.zero);
    });

    test('near the end of a song it fades into the next by itself, once', () {
      withPlayer((time) {
        at(time, made[0], 100);
        expect(made, hasLength(1));
        at(time, made[0], 177);
        at(time, made[0], 178);
        time.elapse(const Duration(seconds: 5));
        expect(player.current!.title, 'Bravo');
        expect(player.queueIndex, 1);
      });
    });

    test('no fading by itself when the song repeats or nothing follows', () {
      withPlayer((time) {
        player.setRepeat(RepeatMode.one);
        at(time, made[0], 178);
        expect(made, hasLength(1));
        player.setRepeat(RepeatMode.off);
        player.playQueueAt(3);
        time.elapse(const Duration(seconds: 5));
        final now = made.length;
        final url = made.last.url;
        at(time, made.last, 178);
        expect(made, hasLength(now));
        expect(made.last.url, url);
      });
    });
  });
}
