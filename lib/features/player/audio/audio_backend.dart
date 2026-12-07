import 'dart:async';

import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/services.dart' show MethodChannel;
import 'package:just_audio/just_audio.dart';

import '../eq/eq_model.dart';

/// Which of Android's own sound effects (bass boost, stereo width) work: for [SoundEffects] results, true
/// when off or working, false when asked for and refused.
typedef SoundEffectsWork = ({bool bass, bool width, bool reverb});

/// Thrown when a file cannot be loaded or played.
class AudioBackendException implements Exception {
  AudioBackendException(this.message);

  /// Plain-language reason, safe to show to the user.
  final String message;

  @override
  String toString() => 'AudioBackendException: $message';
}

/// The smallest audio surface the engine needs. The real implementation wraps
/// just_audio; tests use a fake so queue/engine logic runs without plugins.
abstract class AudioBackend {
  /// Playback position updates while playing.
  Stream<Duration> get positionStream;

  /// The position right now (not the last update from [positionStream]).
  Duration get position;

  /// Actual playing/paused state of the underlying player.
  Stream<bool> get playingStream;

  /// Fires when the loaded track plays to its end.
  Stream<void> get completedStream;

  /// The loaded source's duration once known (streams often learn it late).
  Stream<Duration?> get durationStream;

  /// Playback problems after a track was loaded (e.g. a stream that dropped),
  /// as plain-language messages.
  Stream<String> get errorStream;

  /// Fires when playback moved on by itself to the track given to [setNext]
  /// (with no gap). Carries that track's file path.
  Stream<String?> get advancedStream;

  /// Gets a local file ready to follow the loaded track with no gap. Null
  /// removes it. Replaced by the next [load].
  Future<void> setNext(String? filePath);

  /// Loads a local file and returns its duration if known.
  Future<Duration?> load(String filePath);

  /// Opens an internet audio URL and returns its duration if known. May take
  /// a few seconds while the stream buffers.
  Future<Duration?> loadUrl(String url);

  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);

  /// 0.0–1.0
  Future<void> setVolume(double volume);

  /// 0.5–2.0 (1.0 = normal).
  Future<void> setSpeed(double speed);

  /// True when [crossfadeTo] works (two players are available).
  bool get supportsCrossfade;

  /// Starts [filePath] on a second player and fades into it over [length].
  /// Completes when the change is done (the new song is then the one playing and
  /// [advancedStream] has fired), or with false if it could not be done.
  ///
  /// [immediate] starts the fade now over the full [length] (Next was pressed);
  /// otherwise it waits so the fade ends with the song.
  Future<bool> crossfadeTo(String filePath, Duration length, {bool immediate = false});

  /// The bands of the phone's equalizer, or null when it has none (or has not
  /// been set up yet: Android does that when the first song is loaded).
  Future<EqBands?> equalizerBands();

  /// Switches the equalizer on or off and sets the gain (dB) of each band.
  Future<void> setEqualizer({required bool enabled, required List<double> gains});

  /// Raises (+) or lowers (-) the whole sound by [db], before the volume.
  Future<void> setPreamp(double db);

  /// Android's id for this backend's sound (for the visualizer); null if not known.
  int? get audioSessionId;

  /// Our own multi-band equalizer: one filter per entry of [centersHz], with
  /// [gains] in dB and an optional limiter against clipping. Returns false if
  /// this phone cannot do it (the caller then uses [setEqualizer]).
  Future<bool> setTrueEqualizer({
    required bool enabled,
    required List<double> centersHz,
    required List<double> gains,
    required bool limiter,
    CompressorLevel compressor = CompressorLevel.off,
  });

  /// Whether the equalizer above is really working: null before it was tried (or
  /// while it waits for the first song), then true or false.
  bool? get trueEqualizerActive;

  /// Android's own bass boost and stereo width, each from 0 (off, nothing attached to the sound) to
  /// 1000, and a room sound ([reverb]: 0 off, 1 small room ... 6 plate). They are kept apart from the
  /// equalizer, which they do not touch. Says which work.
  Future<SoundEffectsWork> setSoundEffects({required int bass, required int width, int reverb = 0});

  /// Which of the three this phone has at all (all false where there are none).
  Future<SoundEffectsWork> soundEffectsAvailable();

  Future<void> dispose();
}

class JustAudioBackend implements AudioBackend {
  /// No effects are given to the audio plugin itself: its Android equalizer is asked for its bands while a song loads, even
  /// when Android has not made it yet, and then every song fails. They are made by the app's own code instead (see
  /// EffectsSupport.kt), once there is a sound.
  JustAudioBackend() : _player = AudioPlayer() {
    if (Platform.isAndroid) {
      _sessions = _player.androidAudioSessionIdStream.listen((id) {
        if (id == null || id <= 0) return;
        unawaited(_applyEq());
        unawaited(_applyLoudness());
      });
    }
  }

  final AudioPlayer _player;
  StreamSubscription<int?>? _sessions;
  final _firstSong = Completer<void>();
  double _boostDb = 0;

  double _volume = 1.0;
  double _preampFactor = 1.0;

  /// Turning the whole sound up uses the phone's loudness enhancer; turning it
  /// down lowers the player's volume.
  @override
  Future<void> setPreamp(double db) async {
    _preampFactor = db < 0 ? math.pow(10, db / 20).toDouble() : 1.0;
    _boostDb = db > 0 ? db : 0;
    await _player.setVolume((_volume * _preampFactor).clamp(0.0, 1.0));
    await _applyLoudness();
  }

  Future<void> _applyLoudness() async {
    final id = audioSessionId;
    if (id == null || id <= 0) return;
    try {
      await _effects.invokeMethod<bool>('loudness', {'session': id, 'db': _boostDb});
    } catch (_) {
      // Not available on this phone: the preamp then only lowers.
    }
  }

  @override
  int? get audioSessionId => Platform.isAndroid ? _player.androidAudioSessionId : null;

  // ----------------------------------------------------- our own equalizer

  static const _dynamics = MethodChannel('remotetunes/dynamics');
  ({bool enabled, List<double> hz, List<double> gains, bool limiter, CompressorLevel compressor})? _trueWanted;
  bool? _trueActive;
  int? _trueSession;

  @override
  bool? get trueEqualizerActive => _trueActive;

  @override
  Future<bool> setTrueEqualizer({
    required bool enabled,
    required List<double> centersHz,
    required List<double> gains,
    required bool limiter,
    CompressorLevel compressor = CompressorLevel.off,
  }) async {
    if (!Platform.isAndroid) return false;
    _trueWanted = (enabled: enabled, hz: [...centersHz], gains: [...gains], limiter: limiter, compressor: compressor);
    final id = audioSessionId;
    // No sound loaded yet: it is applied as soon as there is one.
    if (id == null || id <= 0) {
      try {
        final ok = await _dynamics.invokeMethod<bool>('supported') ?? false;
        _trueActive = ok ? null : false;
        return ok;
      } catch (_) {
        _trueActive = false;
        return false;
      }
    }
    return _applyTrue();
  }

  Future<bool> _applyTrue() async {
    final want = _trueWanted;
    final id = audioSessionId;
    if (want == null || id == null || id <= 0) return false;
    try {
      final ok = await _dynamics.invokeMethod<bool>('set', {
            'session': id,
            'enabled': want.enabled,
            'hz': want.hz,
            'gains': want.gains,
            'limiter': want.limiter,
            'compressor': want.compressor.on,
            'threshold': want.compressor.thresholdDb,
            'ratio': want.compressor.ratio,
            'attack': want.compressor.attackMs,
            'release': want.compressor.releaseMs,
            'makeup': want.compressor.makeupDb,
          }) ??
          false;
      _trueSession = ok ? id : _trueSession;
      // Turning it off is not a failure.
      _trueActive = want.enabled || want.compressor.on ? ok : _trueActive;
      return ok;
    } catch (_) {
      _trueActive = false;
      return false;
    }
  }

  // ------------------------------------------------- bass boost and stereo width

  static const _effects = MethodChannel('remotetunes/effects');
  ({int bass, int width, int reverb})? _fxWanted;
  int? _fxSession;

  @override
  Future<SoundEffectsWork> soundEffectsAvailable() async {
    if (!Platform.isAndroid) return (bass: false, width: false, reverb: false);
    try {
      final r = await _effects.invokeMapMethod<String, bool>('supported');
      return (bass: r?['bass'] ?? false, width: r?['width'] ?? false, reverb: r?['reverb'] ?? false);
    } catch (_) {
      return (bass: false, width: false, reverb: false);
    }
  }

  @override
  Future<SoundEffectsWork> setSoundEffects({required int bass, required int width, int reverb = 0}) async {
    if (!Platform.isAndroid) return (bass: bass == 0, width: width == 0, reverb: reverb == 0);
    _fxWanted = (bass: bass, width: width, reverb: reverb);
    return _applyEffects();
  }

  Future<SoundEffectsWork> _applyEffects() async {
    final want = _fxWanted;
    if (want == null) return (bass: true, width: true, reverb: true);
    final id = audioSessionId;
    // No sound loaded yet: it is applied when one begins (the controller asks again then).
    if (id == null || id <= 0) return (bass: true, width: true, reverb: true);
    try {
      final r = await _effects.invokeMapMethod<String, bool>('set', {'session': id, 'bass': want.bass, 'width': want.width, 'reverb': want.reverb});
      _fxSession = want.bass > 0 || want.width > 0 || want.reverb > 0 ? id : null;
      return (bass: r?['bass'] ?? false, width: r?['width'] ?? false, reverb: r?['reverb'] ?? false);
    } catch (_) {
      return (bass: want.bass == 0, width: want.width == 0, reverb: want.reverb == 0);
    }
  }

  @override
  bool get supportsCrossfade => false;

  @override
  Future<bool> crossfadeTo(String filePath, Duration length, {bool immediate = false}) async =>
      false;

  /// Answers once a first song has been loaded (the equalizer belongs to a sound).
  @override
  Future<EqBands?> equalizerBands() async {
    if (!Platform.isAndroid) return null;
    await _firstSong.future;
    var id = audioSessionId;
    try {
      id ??= await _player.androidAudioSessionIdStream
          .firstWhere((v) => v != null && v > 0)
          .timeout(const Duration(seconds: 5));
      if (id == null) return null;
      final r = await _effects.invokeMapMethod<String, Object?>('eqBands', {'session': id});
      final centers = [for (final c in (r?['centers'] as List?) ?? const []) (c as num).toDouble()];
      if (r == null || centers.isEmpty) return null;
      return EqBands(minDb: (r['min'] as num).toDouble(), maxDb: (r['max'] as num).toDouble(), centersHz: centers);
    } catch (_) {
      return null;
    }
  }

  ({bool enabled, List<double> gains})? _eqWanted;

  @override
  Future<void> setEqualizer({required bool enabled, required List<double> gains}) async {
    _eqWanted = (enabled: enabled, gains: [...gains]);
    await _applyEq();
  }

  Future<void> _applyEq() async {
    final want = _eqWanted;
    final id = audioSessionId;
    // No sound yet: applied as soon as there is one.
    if (want == null || id == null || id <= 0) return;
    try {
      await _effects.invokeMethod<bool>('eqSet', {'session': id, 'enabled': want.enabled, 'gains': want.gains});
    } catch (_) {
      // The phone's equalizer could not be reached: the song still plays, only without it.
    }
  }

  void _songLoaded() {
    if (!_firstSong.isCompleted) _firstSong.complete();
    unawaited(_applyTrue());
    unawaited(_applyEq());
    unawaited(_applyLoudness());
  }

  // The player holds a short list: the loaded track and, after it, the one
  // given to setNext, so the change between them is gapless.
  final List<String?> _paths = [null]; // what is at each index (null: a link)
  int _baseIndex = 0;
  bool _indexWatched = false;
  Future<void> _nextWork = Future.value();
  final StreamController<String?> _advanced = StreamController<String?>.broadcast();

  void _watchIndex() {
    if (_indexWatched) return;
    _indexWatched = true;
    _player.currentIndexStream.listen((i) {
      if (i == null || i <= _baseIndex) return;
      _baseIndex = i;
      _advanced.add(i < _paths.length ? _paths[i] : null);
    });
  }

  @override
  Stream<String?> get advancedStream => _advanced.stream;

  @override
  Future<void> setNext(String? filePath) {
    final job = _nextWork.then((_) async {
      final nextIndex = _baseIndex + 1;
      try {
        if (_paths.length > nextIndex) {
          if (_paths[nextIndex] == filePath) return;
          await _player.removeAudioSourceAt(nextIndex);
          _paths.removeRange(nextIndex, _paths.length);
        }
        if (filePath != null) {
          await _player.addAudioSource(AudioSource.file(filePath));
          _paths.add(filePath);
        }
      } catch (_) {
        // No gapless change this time; the track after this one loads normally.
        _paths.removeRange(
            (_baseIndex + 1).clamp(0, _paths.length), _paths.length);
      }
    });
    _nextWork = job;
    return job;
  }

  @override
  Stream<Duration> get positionStream => _player.positionStream;

  @override
  Duration get position => _player.position;

  @override
  Stream<bool> get playingStream => _player.playingStream;

  @override
  Stream<void> get completedStream => _player.processingStateStream
      .where((s) => s == ProcessingState.completed)
      .map((_) {});

  @override
  Stream<Duration?> get durationStream => _player.durationStream;

  @override
  Stream<String> get errorStream => _player.errorStream.map(
        (_) => 'Playback stopped. The connection may have dropped, or the '
            'audio could not be read.',
      );

  void _resetList(String? path) {
    _watchIndex();
    _baseIndex = 0;
    _paths
      ..clear()
      ..add(path);
  }

  @override
  Future<Duration?> load(String filePath) async {
    try {
      _resetList(filePath);
      final length = await _player.setFilePath(filePath);
      _songLoaded();
      return length;
    } on PlayerInterruptedException {
      // A newer load replaced this one; not an error for the user.
      return null;
    } on PlayerException {
      throw AudioBackendException(
        "This file couldn't be played. It may be damaged or in a format "
        'this phone does not support.',
      );
    } catch (_) {
      throw AudioBackendException("This file couldn't be played.");
    }
  }

  @override
  Future<Duration?> loadUrl(String url) async {
    try {
      _resetList(null);
      final length = await _player.setUrl(url);
      _songLoaded();
      return length;
    } on PlayerInterruptedException {
      return null;
    } on PlayerException {
      throw AudioBackendException(
        "The Player couldn't play this link. It may not be a direct audio "
        'file, may be in a format this phone does not support, or the '
        'connection may have dropped.',
      );
    } catch (_) {
      throw AudioBackendException("The Player couldn't play this link.");
    }
  }

  @override
  Future<void> play() async {
    // just_audio's play() completes only when playback ends or pauses, so it
    // must not be awaited here.
    unawaited(_player.play());
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> setVolume(double volume) {
    _volume = volume;
    return _player.setVolume((volume * _preampFactor).clamp(0.0, 1.0));
  }

  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed);

  @override
  Future<void> dispose() async {
    await _sessions?.cancel();
    final fx = _fxSession ?? audioSessionId;
    if (fx != null) {
      try {
        await _effects.invokeMethod<void>('release', {'session': fx});
      } catch (_) {}
    }
    final id = _trueSession;
    if (id != null) {
      try {
        await _dynamics.invokeMethod<void>('release', {'session': id});
      } catch (_) {}
    }
    await _player.dispose();
  }
}
