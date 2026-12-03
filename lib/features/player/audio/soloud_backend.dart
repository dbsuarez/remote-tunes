import 'dart:async';
import 'dart:math' as math;

import 'package:audio_session/audio_session.dart';
import 'package:flutter_soloud/flutter_soloud.dart';

import '../eq/eq_model.dart';
import 'audio_backend.dart';

/// How one of the room sounds is made with SoLoud's reverb: how big the room is, how much the highs die
/// away, and how much of the reverb is mixed in.
typedef StudioRoom = ({double size, double damp, double wet});

/// The room sounds of the Equalizer page (1 small room ... 6 plate) for the studio engine; null for 0 (none).
StudioRoom? studioRoom(int preset) => switch (preset) {
      1 => (size: 0.35, damp: 0.6, wet: 0.18),
      2 => (size: 0.5, damp: 0.5, wet: 0.22),
      3 => (size: 0.65, damp: 0.45, wet: 0.26),
      4 => (size: 0.78, damp: 0.4, wet: 0.3),
      5 => (size: 0.9, damp: 0.3, wet: 0.35),
      6 => (size: 0.7, damp: 0.15, wet: 0.3),
      _ => null,
    };

/// The bass boost (0 to 1000) as SoLoud's bass boost: how much it is mixed in and how strong it is.
({double wet, double boost}) studioBass(int strength) {
  final s = strength.clamp(0, 1000) / 1000;
  return (wet: s, boost: 1 + s * 5);
}

/// The studio engine (experimental): plays with SoLoud instead of Android's media player, so the sound can
/// go through its own effects (a real room reverb, bass boost). It plays files on this phone only, one
/// after the other (no gapless, no crossfade), and has no equalizer or visualizer yet. The usual engine
/// stays the default; this one is chosen in Settings.
class SoLoudBackend implements AudioBackend {
  final _position = StreamController<Duration>.broadcast();
  final _playing = StreamController<bool>.broadcast();
  final _completed = StreamController<void>.broadcast();
  final _duration = StreamController<Duration?>.broadcast();
  final _errors = StreamController<String>.broadcast();
  final _advanced = StreamController<String?>.broadcast();

  AudioSource? _source;
  SoundHandle? _handle;
  bool _isPlaying = false;
  bool _ending = false;
  double _volume = 1;
  double _preamp = 1;
  double _speed = 1;
  Timer? _ticker;
  Future<void>? _starting;
  StreamSubscription<AudioInterruptionEvent>? _interruptions;
  StreamSubscription<void>? _unplugged;
  bool _interrupted = false;

  int _bass = 0;
  int _room = 0;

  SoLoud get _so => SoLoud.instance;

  Future<void> _ready() => _starting ??= () async {
        try {
          if (!_so.isInitialized) await _so.init();
        } catch (_) {
          _starting = null;
          rethrow;
        }
      }();

  @override
  Stream<Duration> get positionStream => _position.stream;

  @override
  Duration get position {
    final h = _handle;
    if (h == null || !_so.getIsValidVoiceHandle(h)) return Duration.zero;
    return _so.getPosition(h);
  }

  @override
  Stream<bool> get playingStream => _playing.stream;

  @override
  Stream<void> get completedStream => _completed.stream;

  @override
  Stream<Duration?> get durationStream => _duration.stream;

  @override
  Stream<String> get errorStream => _errors.stream;

  @override
  Stream<String?> get advancedStream => _advanced.stream;

  /// Nothing is lined up: each song starts when the one before it has ended.
  @override
  Future<void> setNext(String? filePath) async {}

  @override
  Future<Duration?> load(String filePath) async {
    await _ready();
    await _drop();
    try {
      final source = await _so.loadFile(filePath, mode: LoadMode.disk);
      _source = source;
      await _makeVoice(paused: true, from: Duration.zero);
      final length = _so.getLength(source);
      _duration.add(length);
      return length;
    } catch (e) {
      _source = null;
      _handle = null;
      throw AudioBackendException('The studio engine could not play this song ($e). Switch it off in Settings to go back.');
    }
  }

  @override
  Future<Duration?> loadUrl(String url) =>
      throw AudioBackendException('The studio engine plays songs on this phone only. Turn it off in Settings to play from the internet.');

  /// A new voice of the loaded song, with the effects that are on, starting at [from].
  Future<void> _makeVoice({required bool paused, required Duration from}) async {
    final source = _source;
    if (source == null) return;
    final old = _handle;
    _ending = true;
    if (old != null && _so.getIsValidVoiceHandle(old)) await _so.stop(old);
    _ending = false;
    final room = studioRoom(_room);
    // A filter is only switched on or off when it is not already so (SoLoud refuses otherwise).
    final verb = source.filters.freeverbFilter;
    final boost = source.filters.bassBoostFilter;
    _setFilter(verb.isActive, verb.activate, verb.deactivate, room != null);
    _setFilter(boost.isActive, boost.activate, boost.deactivate, _bass > 0);
    final handle = await _so.play(source, volume: _volume * _preamp, paused: true);
    if (room != null) {
      source.filters.freeverbFilter.wet(soundHandle: handle).value = room.wet;
      source.filters.freeverbFilter.roomSize(soundHandle: handle).value = room.size;
      source.filters.freeverbFilter.damp(soundHandle: handle).value = room.damp;
    }
    if (_bass > 0) {
      final b = studioBass(_bass);
      source.filters.bassBoostFilter.wet(soundHandle: handle).value = b.wet;
      source.filters.bassBoostFilter.boost(soundHandle: handle).value = b.boost;
    }
    if (_speed != 1) _so.setRelativePlaySpeed(handle, _speed);
    if (from > Duration.zero) _so.seek(handle, from);
    _handle = handle;
    unawaited(source.allInstancesFinished.first.then((_) {
      // Only the end of the song, not a voice we stopped to change the effects.
      if (!_ending && _source == source && _handle == handle) _finished();
    }).catchError((Object _) {}));
    if (!paused) _so.setPause(handle, false);
  }

  static void _setFilter(bool active, void Function() activate, void Function() deactivate, bool on) {
    try {
      if (on && !active) activate();
      if (!on && active) deactivate();
    } catch (_) {
      // A filter that cannot be changed leaves the song plain.
    }
  }

  void _finished() {
    _isPlaying = false;
    _ticker?.cancel();
    _ticker = null;
    _playing.add(false);
    _completed.add(null);
  }

  Future<void> _drop() async {
    _ticker?.cancel();
    _ticker = null;
    _ending = true;
    final h = _handle;
    final s = _source;
    _handle = null;
    _source = null;
    try {
      if (h != null && _so.getIsValidVoiceHandle(h)) await _so.stop(h);
      if (s != null) await _so.disposeSource(s);
    } catch (_) {
      // Already gone.
    }
    _ending = false;
    if (_isPlaying) {
      _isPlaying = false;
      _playing.add(false);
    }
  }

  /// Asks Android for the sound, and stops for calls, other players and pulled-out headphones.
  Future<void> _takeFocus() async {
    try {
      final session = await AudioSession.instance;
      await session.setActive(true);
      _interruptions ??= session.interruptionEventStream.listen((e) {
        if (e.type == AudioInterruptionType.duck) return;
        if (e.begin) {
          _interrupted = _isPlaying;
          if (_isPlaying) unawaited(pause());
        } else if (_interrupted && e.type == AudioInterruptionType.pause) {
          _interrupted = false;
          unawaited(play());
        } else {
          _interrupted = false;
        }
      });
      _unplugged ??= session.becomingNoisyEventStream.listen((_) {
        _interrupted = false;
        unawaited(pause());
      });
    } catch (_) {
      // Plays without it.
    }
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (_isPlaying) _position.add(position);
    });
  }

  @override
  Future<void> play() async {
    final h = _handle;
    if (h == null) return;
    await _takeFocus();
    if (!_so.getIsValidVoiceHandle(h)) return;
    _so.setPause(h, false);
    _isPlaying = true;
    _playing.add(true);
    _startTicker();
  }

  @override
  Future<void> pause() async {
    final h = _handle;
    if (h != null && _so.getIsValidVoiceHandle(h)) _so.setPause(h, true);
    _ticker?.cancel();
    _ticker = null;
    if (_isPlaying) {
      _isPlaying = false;
      _playing.add(false);
    }
    _position.add(position);
  }

  @override
  Future<void> seek(Duration position) async {
    final h = _handle;
    if (h != null && _so.getIsValidVoiceHandle(h)) _so.seek(h, position);
    _position.add(position);
  }

  @override
  Future<void> setVolume(double volume) async {
    _volume = volume.clamp(0.0, 1.0);
    _applyVolume();
  }

  void _applyVolume() {
    final h = _handle;
    if (h != null && _so.getIsValidVoiceHandle(h)) _so.setVolume(h, _volume * _preamp);
  }

  @override
  Future<void> setSpeed(double speed) async {
    _speed = speed.clamp(0.5, 2.0);
    final h = _handle;
    if (h != null && _so.getIsValidVoiceHandle(h)) _so.setRelativePlaySpeed(h, _speed);
  }

  @override
  bool get supportsCrossfade => false;

  @override
  Future<bool> crossfadeTo(String filePath, Duration length, {bool immediate = false}) async => false;

  // No equalizer yet in this engine.
  @override
  Future<EqBands?> equalizerBands() async => null;

  @override
  Future<void> setEqualizer({required bool enabled, required List<double> gains}) async {}

  /// Turning the sound down lowers the volume; turning it up (up to +6 dB here) raises it past 1.
  @override
  Future<void> setPreamp(double db) async {
    _preamp = math.pow(10, db.clamp(-24.0, 6.0) / 20).toDouble();
    _applyVolume();
  }

  @override
  int? get audioSessionId => null;

  @override
  bool? get trueEqualizerActive => false;

  @override
  Future<bool> setTrueEqualizer({
    required bool enabled,
    required List<double> centersHz,
    required List<double> gains,
    required bool limiter,
    CompressorLevel compressor = CompressorLevel.off,
  }) async =>
      false;

  @override
  Future<SoundEffectsWork> soundEffectsAvailable() async => (bass: true, width: false, reverb: true);

  /// Bass boost and the room sound work here; the stereo width does not (it is refused when asked for).
  @override
  Future<SoundEffectsWork> setSoundEffects({required int bass, required int width, int reverb = 0}) async {
    final changed = bass != _bass || reverb != _room;
    _bass = bass;
    _room = reverb;
    if (changed && _source != null) {
      // The effects are fixed when a voice starts: carry on from the same place with the new ones.
      final was = _isPlaying;
      final at = position;
      try {
        await _makeVoice(paused: !was, from: at);
      } catch (_) {
        return (bass: bass == 0, width: width == 0, reverb: reverb == 0);
      }
    }
    return (bass: true, width: width == 0, reverb: true);
  }

  @override
  Future<void> dispose() async {
    _ticker?.cancel();
    await _interruptions?.cancel();
    await _unplugged?.cancel();
    await _drop();
    for (final c in [_position, _playing, _completed, _duration, _errors, _advanced]) {
      await c.close();
    }
  }
}
