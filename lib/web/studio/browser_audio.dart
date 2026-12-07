/// What plays sound in the browser for the studio. The player talks to this small interface so it can be tried in a
/// test; the real one is `just_audio`, which plays through the browser's audio element (the songs are read from their
/// public links, so no key is needed to listen).
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:just_audio/just_audio.dart';

abstract class BrowserAudio {
  /// Loads [url] (and starts nothing).
  Future<void> setSource(String url);
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration to);
  Future<void> setVolume(double volume);
  Future<void> setSpeed(double speed);

  /// Where the song is, about every fifth of a second while it plays.
  Stream<Duration> get position;

  /// How long the loaded song is (null: not known yet).
  Stream<Duration?> get duration;

  /// Whether it is playing.
  Stream<bool> get playing;

  /// Fires once each time a song plays to its end.
  Stream<void> get completed;

  /// A problem with the song that was loaded (it cannot be reached or played).
  Stream<String> get problems;

  Future<void> dispose();
}

class JustAudioBrowser implements BrowserAudio {
  JustAudioBrowser() : _player = AudioPlayer() {
    _sub = _player.playerStateStream.listen((s) {
      if (s.processingState == ProcessingState.completed && !_ended) {
        _ended = true;
        // Only the real end of a song counts: a song that is just loaded (or was just stopped) may report "completed" for a
        // moment, which must not move on to the next song.
        final length = _player.duration;
        final at = _player.position;
        if (_ready && length != null && length > Duration.zero && at >= length - const Duration(milliseconds: 1500)) _done.add(null);
      } else if (s.processingState != ProcessingState.completed) {
        _ended = false;
      }
    });
  }

  final AudioPlayer _player;
  final _done = StreamController<void>.broadcast();
  final _bad = StreamController<String>.broadcast();
  StreamSubscription<PlayerState>? _sub;
  bool _ended = false;

  /// The song named last is loaded and may be listened to.
  bool _ready = false;

  @override
  Future<void> setSource(String url) async {
    _ended = false;
    _ready = false;
    try {
      // The song before is stopped first, so the new one starts from a known state (not "still playing").
      try {
        await _player.stop();
      } catch (_) {}
      await _player.setUrl(url);
      _ready = true;
    } catch (e) {
      _bad.add('That song could not be played. Check the public address of your bucket and its CORS settings.');
    }
  }

  @override
  Future<void> play() async {
    try {
      // Completes when the song ends, so it is not waited for.
      unawaited(_player.play());
    } catch (_) {}
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration to) => _player.seek(to);

  @override
  Future<void> setVolume(double volume) => _player.setVolume(volume.clamp(0.0, 1.0));

  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed.clamp(0.25, 4.0));

  @override
  Stream<Duration> get position => _player.positionStream;

  @override
  Stream<Duration?> get duration => _player.durationStream;

  @override
  Stream<bool> get playing => _player.playingStream;

  @override
  Stream<void> get completed => _done.stream;

  @override
  Stream<String> get problems => _bad.stream;

  @override
  Future<void> dispose() async {
    await _sub?.cancel();
    await _done.close();
    await _bad.close();
    await _player.dispose();
  }
}

/// Two players made to sound like one, so a song can fade in while the one before fades out. The second is made the
/// first time it is needed. Whatever is asked or heard is about the song that is coming in.
class CrossfadeAudio implements BrowserAudio {
  CrossfadeAudio(this._make, {DateTime Function()? now}) : _now = now ?? DateTime.now {
    _active = _add();
  }

  final BrowserAudio Function() _make;
  final DateTime Function() _now;

  late BrowserAudio _active;
  BrowserAudio? _idle;

  /// The song fading out (it is [_idle]; null: no fade under way).
  BrowserAudio? _leaving;
  Timer? _ramp;
  double _volume = 1;
  double _speed = 1;
  double _in = 1;
  double _out = 0;

  /// Which song was asked for last, and whether it is to start once loaded.
  int _song = 0;
  bool _go = false;

  final _positions = StreamController<Duration>.broadcast();
  final _durations = StreamController<Duration?>.broadcast();
  final _playings = StreamController<bool>.broadcast();
  final _ends = StreamController<void>.broadcast();
  final _bad = StreamController<String>.broadcast();
  final _subs = <StreamSubscription<Object?>>[];

  BrowserAudio _add() {
    final a = _make();
    _subs.addAll([
      a.position.listen((p) {
        if (a == _active) _positions.add(p);
      }),
      a.duration.listen((d) {
        if (a == _active) _durations.add(d);
      }),
      a.playing.listen((p) {
        if (a == _active) _playings.add(p);
      }),
      a.completed.listen((_) {
        if (a == _active) _ends.add(null);
      }),
      a.problems.listen((m) {
        if (a == _active) _bad.add(m);
      }),
    ]);
    return a;
  }

  /// Loads [url] on the other player and brings it in over [length], from where [from] says once it has loaded.
  Future<void> fadeTo(String url, Duration length, {Duration Function()? from}) async {
    _finish();
    final song = ++_song;
    _go = true;
    final old = _active;
    final next = _idle ?? _add();
    _idle = old;
    _leaving = old;
    _active = next;
    _in = 0;
    _out = 1;
    await next.setVolume(0);
    await next.setSpeed(_speed);
    await next.setSource(url);
    if (song != _song || !_go) return;
    final at = from?.call() ?? Duration.zero;
    if (at > const Duration(milliseconds: 250)) await next.seek(at);
    await next.play();
    // Something else took over (a seek ends the fade at once).
    if (song != _song || _leaving != old) return;
    final began = _now();
    _ramp = Timer.periodic(const Duration(milliseconds: 50), (_) {
      // By the clock, not by counting: a tab in the background is woken less often.
      final done = _now().difference(began).inMicroseconds / math.max(1, length.inMicroseconds);
      if (done >= 1) {
        _finish();
        return;
      }
      // The two together stay about as loud as one.
      _in = math.sin(done * math.pi / 2);
      _out = math.cos(done * math.pi / 2);
      unawaited(next.setVolume(_volume * _in));
      unawaited(old.setVolume(_volume * _out));
    });
  }

  /// Ends a fade: the old song stops, the new one is at full volume.
  void _finish() {
    _ramp?.cancel();
    _ramp = null;
    final old = _leaving;
    if (old == null) return;
    _leaving = null;
    _in = 1;
    _out = 0;
    unawaited(old.pause());
    unawaited(_active.setVolume(_volume));
  }

  @override
  Future<void> setSource(String url) {
    _finish();
    _song++;
    return _active.setSource(url);
  }

  @override
  Future<void> play() {
    _go = true;
    return _active.play();
  }

  @override
  Future<void> pause() {
    _go = false;
    _finish();
    return _active.pause();
  }

  @override
  Future<void> seek(Duration to) {
    _finish();
    return _active.seek(to);
  }

  @override
  Future<void> setVolume(double volume) async {
    _volume = volume;
    await _active.setVolume(volume * _in);
    await _leaving?.setVolume(volume * _out);
  }

  @override
  Future<void> setSpeed(double speed) async {
    _speed = speed;
    await _active.setSpeed(speed);
    await _idle?.setSpeed(speed);
  }

  @override
  Stream<Duration> get position => _positions.stream;

  @override
  Stream<Duration?> get duration => _durations.stream;

  @override
  Stream<bool> get playing => _playings.stream;

  @override
  Stream<void> get completed => _ends.stream;

  @override
  Stream<String> get problems => _bad.stream;

  @override
  Future<void> dispose() async {
    _ramp?.cancel();
    _song++;
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    await _active.dispose();
    await _idle?.dispose();
  }
}
