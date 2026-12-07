import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:audio_session/audio_session.dart';
import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:http/http.dart' as http;

import '../eq/eq_model.dart';
import '../playback_log.dart';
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
  return (wet: s, boost: 1 + s * 3);
}

/// How much the whole sound is turned down (dB, 0 or more) while the bass boost is on, so the stronger low notes
/// leave room before the sound clips.
double studioBassHeadroomDb(int strength) => strength.clamp(0, 1000) / 1000 * 4.5;

/// Whether a curve (dB at the control points) boosts enough to need the limiter's help.
bool studioNeedsLimiter(int bassStrength, List<double> eqDb) =>
    bassStrength > 0 || eqDb.any((g) => g > 3);

/// The middle (Hz) of each of the eight bands of the studio engine's equalizer (our own filters, see third_party/flutter_soloud).
const studioEqPoints = <double>[45, 100, 230, 500, 1100, 2400, 5300, 12000];

/// The gain (dB) the app's equalizer wants at each of [studioEqPoints], from up to two curves (the phone-style
/// bands and the ten sliders), each given as dB at some frequencies. A curve that is off is [null].
List<double> studioEqCurve(List<({List<double> hz, List<double> db})?> curves) => [
      for (final point in studioEqPoints)
        curves.fold<double>(0, (sum, c) => c == null || c.hz.isEmpty ? sum : sum + interpolateDb(c.hz, c.db, point)),
    ];

/// A gain in dB as SoLoud's equalizer volume (a factor from 0 to 4).
double studioEqVolume(double db) => math.pow(10, db / 20).toDouble().clamp(0.0, 4.0);

/// What the rest of the app needs to know about the studio engine: it is the one playing, and its own picture of the sound
/// for the visualizer (Android's visualizer cannot hear it).
abstract interface class StudioEngine {
  /// How loud each of [bars] ranges of the sound is now, 0 to 1; null when it cannot be told.
  List<double>? spectrum(int bars);
}

/// [fft] (256 values, low to high) as [bars] values 0 to 1: each bar covers a wider range than the one below it, as the ear
/// hears, and shows the loudest in it.
List<double> studioSpectrum(List<double> fft, int bars) {
  final out = <double>[];
  var from = 0;
  for (var i = 0; i < bars; i++) {
    final to = math.max(from + 1, math.pow(fft.length, (i + 1) / bars).round()).clamp(0, fft.length);
    var top = 0.0;
    for (var j = from; j < to; j++) {
      if (fft[j] > top) top = fft[j];
    }
    out.add(math.sqrt(top.clamp(0.0, 1.0)));
    from = to.clamp(0, fft.length - 1);
  }
  return out;
}

/// The largest internet song the studio engine will download to play.
const studioMaxDownload = 250 * 1024 * 1024;

/// Downloads the song at [url] into a file in [dir]: SoLoud plays files. A stream that never ends (internet radio) is given up.
Future<File> studioDownload(String url, {required Directory dir, http.Client? client, Duration timeout = const Duration(seconds: 90)}) async {
  final c = client ?? http.Client();
  final file = File('${dir.path}${Platform.pathSeparator}studio_${DateTime.now().microsecondsSinceEpoch}.audio');
  IOSink? sink;
  try {
    final res = await c.send(http.Request('GET', Uri.parse(url))).timeout(const Duration(seconds: 20));
    if (res.statusCode >= 300) throw AudioBackendException('The server answered ${res.statusCode}.');
    if (res.headers.containsKey('icy-name') || res.headers.containsKey('icy-br')) {
      throw AudioBackendException('This is internet radio, which never ends.');
    }
    final out = sink = file.openWrite();
    var size = 0;
    await out.addStream(res.stream.map((chunk) {
      size += chunk.length;
      if (size > studioMaxDownload) throw AudioBackendException('The song is too large.');
      return chunk;
    }).timeout(const Duration(seconds: 20))).timeout(timeout);
    await out.close();
    sink = null;
    return file;
  } catch (_) {
    try {
      await sink?.close();
    } catch (_) {}
    try {
      if (file.existsSync()) file.deleteSync();
    } catch (_) {}
    rethrow;
  } finally {
    if (client == null) c.close();
  }
}

/// The smallest change (dB) in any band that is worth running the equalizer for.
const studioEqMinimumDb = 0.2;

/// The studio engine (experimental): plays with SoLoud instead of Android's media player, so the sound can
/// go through its own effects (a real room reverb, bass boost). A song from the internet is downloaded first; songs
/// follow one after the other (no gapless; a crossfade runs two voices). The usual engine stays the default; this one is
/// chosen in Settings.
class SoLoudBackend implements AudioBackend, StudioEngine {
  SoLoudBackend();

  AudioData? _samples;

  @override
  List<double>? spectrum(int bars) {
    try {
      if (!_isPlaying || !_so.isInitialized) return List<double>.filled(bars, 0);
      if (!_so.getVisualizationEnabled()) _so.setVisualizationEnabled(true);
      final data = _samples ??= AudioData(GetSamplesKind.linear);
      data.updateSamples();
      final values = data.getAudioData();
      return values.length < 256 ? null : studioSpectrum(values.sublist(0, 256), bars);
    } catch (_) {
      return null;
    }
  }

  /// Counts the songs asked for, so a slow download that is no longer wanted is dropped.
  int _wanted = 0;
  File? _downloaded;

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

  // A fade into the next song: its own source and voice play under the old ones until the old one is gone.
  Completer<bool>? _fade;
  String? _fadePath;
  AudioSource? _fadeSource;
  SoundHandle? _fadeHandle;
  Timer? _ramp;
  double _t = 0;

  // A voice being replaced, and the voice that vanished without a word: see the ticker.
  bool _switching = false;
  int _gone = 0;
  StreamSubscription<AudioInterruptionEvent>? _interruptions;
  StreamSubscription<void>? _unplugged;
  bool _interrupted = false;

  int _bass = 0;
  int _room = 0;

  // The equalizer, as the app asks for it: the phone-style bands, and the ten sliders (with the limiter).
  bool _bandOn = false;
  List<double> _bandHz = const [];
  List<double> _bandDb = const [];
  bool _tenOn = false;
  List<double> _tenHz = const [];
  List<double> _tenDb = const [];
  bool _limiter = false;
  CompressorLevel _compressor = CompressorLevel.off;
  bool? _trueActive;

  /// The filters the voice playing now was started with (they cannot be added to a voice that is playing).
  Set<String> _voiceFilters = const {};

  /// The equalizer as a gain (dB) at each of SoLoud's control points, from both the five bands and the ten sliders.
  List<double> _eqDb() => studioEqCurve([
          if (_bandOn) (hz: _bandHz, db: _bandDb) else null,
          if (_tenOn) (hz: _tenHz, db: _tenDb) else null,
        ]);

  Set<String> _wantedFilters() => {
        if (studioRoom(_room) != null) 'verb',
        if (_bass > 0) 'boost',
        // Only when it changes something.
        if (_eqDb().any((g) => g.abs() > studioEqMinimumDb)) 'eq',
        if ((_tenOn && _limiter) || studioNeedsLimiter(_bass, _eqDb())) 'limiter',
        if (_compressor.on) 'comp',
      };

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

  /// Changes of the voice (a song loading, the effects being applied) run one after the other: two at once could each start a
  /// voice, and a voice left behind would stop the end of the song from ever being noticed.
  Future<void> _voiceLock = Future<void>.value();

  Future<T> _locked<T>(Future<T> Function() job) {
    final run = _voiceLock.then((_) => job());
    _voiceLock = run.then<void>((_) {}, onError: (Object _) {});
    return run;
  }

  @override
  Future<Duration?> load(String filePath) {
    _wanted++;
    return _loadFile(filePath);
  }

  Future<Duration?> _loadFile(String filePath) => _locked(() async {
        try {
          return await _load(filePath);
        } catch (_) {
          // The sound device may have been taken by something else since the engine started (the karaoke synthesizer opens
          // its own): the engine is started afresh, and the song tried once more.
          await _restart();
          return _load(filePath);
        }
      });

  /// Lets the engine go and starts it again (a song that is loaded is dropped).
  Future<void> _restart() async {
    await _drop();
    try {
      if (_so.isInitialized) _so.deinit();
    } catch (_) {
      // Already gone.
    }
    _starting = null;
  }

  Future<Duration?> _load(String filePath) async {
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
  Future<Duration?> loadUrl(String url) async {
    final mine = ++_wanted;
    final File file;
    try {
      file = await studioDownload(url, dir: Directory.systemTemp);
    } catch (e) {
      throw AudioBackendException('The studio engine could not download this song ($e).');
    }
    // Another song was asked for while this one was on its way.
    if (mine != _wanted) {
      _delete(file);
      return null;
    }
    final before = _downloaded;
    _downloaded = file;
    try {
      return await _loadFile(file.path);
    } finally {
      _delete(before);
    }
  }

  void _delete(File? file) {
    try {
      if (file != null && file.existsSync()) file.deleteSync();
    } catch (_) {
      // The system clears its temporary folder anyway.
    }
  }

  /// A new voice of the loaded song, with the effects that are on, starting at [from].
  Future<void> _makeVoice({required bool paused, required Duration from}) async {
    final source = _source;
    if (source == null) return;
    _switching = true;
    try {
      final old = _handle;
      _ending = true;
      try {
        if (old != null && _so.getIsValidVoiceHandle(old)) await _so.stop(old);
      } finally {
        _ending = false;
      }
      final handle = await _playOn(source, volume: _volume * _preamp * _headroom);
      if (from > Duration.zero) _so.seek(handle, from);
      _handle = handle;
      _watchEnd(source, handle);
      if (!paused) _so.setPause(handle, false);
    } finally {
      _switching = false;
    }
  }

  /// Starts a voice of [source] (paused) with the effects that are on.
  Future<SoundHandle> _playOn(AudioSource source, {required double volume}) async {
    final want = _wantedFilters();
    final f = source.filters;
    // A filter is only switched on or off when it is not already so (SoLoud refuses otherwise).
    _setFilter(f.freeverbFilter.isActive, f.freeverbFilter.activate, f.freeverbFilter.deactivate, want.contains('verb'));
    _setFilter(f.bassBoostFilter.isActive, f.bassBoostFilter.activate, f.bassBoostFilter.deactivate, want.contains('boost'));
    _setFilter(f.equalizerFilter.isActive, f.equalizerFilter.activate, f.equalizerFilter.deactivate, want.contains('eq'));
    _setFilter(f.limiterFilter.isActive, f.limiterFilter.activate, f.limiterFilter.deactivate, want.contains('limiter'));
    _setFilter(f.compressorFilter.isActive, f.compressorFilter.activate, f.compressorFilter.deactivate, want.contains('comp'));
    final handle = await _so.play(source, volume: volume, paused: true);
    _voiceFilters = want;
    _setParams(source, handle);
    if (_speed != 1) _so.setRelativePlaySpeed(handle, _speed);
    return handle;
  }

  /// Tells the app when the voice [handle] of [source] reaches the end of the song. It listens for that voice alone: "all voices of
  /// the song have ended" would never come if another voice of it had been left behind.
  void _watchEnd(AudioSource source, SoundHandle handle) {
    late final StreamSubscription<StreamSoundEvent> sub;
    sub = source.soundEvents.listen((e) {
      if (e.event != SoundEventType.handleIsNoMoreValid || e.handle.id != handle.id) return;
      unawaited(sub.cancel());
      // Only the end of the song, not a voice we stopped to change the effects.
      if (_ending || _source != source || _handle != handle) return;
      // The song ran out while the next one was fading in: the next takes over now.
      if (_fade != null) {
        unawaited(_finishFade());
        return;
      }
      _finished();
    });
  }

  /// Sets what each filter of the voice does (the filters are already on the voice).
  void _setParams(AudioSource source, SoundHandle handle) {
    final f = source.filters;
    try {
      final room = studioRoom(_room);
      if (room != null) {
        f.freeverbFilter.wet(soundHandle: handle).value = room.wet;
        f.freeverbFilter.roomSize(soundHandle: handle).value = room.size;
        f.freeverbFilter.damp(soundHandle: handle).value = room.damp;
      }
      if (_bass > 0) {
        final b = studioBass(_bass);
        f.bassBoostFilter.wet(soundHandle: handle).value = b.wet;
        f.bassBoostFilter.boost(soundHandle: handle).value = b.boost;
      }
      if (_voiceFilters.contains('eq')) {
        final db = _eqDb();
        final eq = f.equalizerFilter;
        final params = [eq.band1, eq.band2, eq.band3, eq.band4, eq.band5, eq.band6, eq.band7, eq.band8];
        for (var i = 0; i < params.length; i++) {
          params[i](soundHandle: handle).value = studioEqVolume(db[i]);
        }
      }
      if (_voiceFilters.contains('limiter')) {
        f.limiterFilter.threshold(soundHandle: handle).value = -3;
        f.limiterFilter.outputCeiling(soundHandle: handle).value = -1;
      }
      if (_voiceFilters.contains('comp')) {
        final c = f.compressorFilter;
        c.threshold(soundHandle: handle).value = _compressor.thresholdDb.clamp(-80.0, 0.0);
        c.ratio(soundHandle: handle).value = _compressor.ratio.clamp(1.0, 10.0);
        c.attackTime(soundHandle: handle).value = _compressor.attackMs.clamp(0.0, 100.0);
        c.releaseTime(soundHandle: handle).value = _compressor.releaseMs.clamp(0.0, 1000.0);
        c.makeupGain(soundHandle: handle).value = _compressor.makeupDb.clamp(-40.0, 40.0);
      }
    } catch (_) {
      // A setting that is refused leaves that effect as it was.
    }
  }

  /// Applies the effects as they are now: a filter that is already on the voice is only set again; a
  /// different set of filters means a new voice from the same place (a very short break).
  Future<void> _refreshEffects() => _locked(() async {
        final source = _source, handle = _handle;
        if (source == null || handle == null || _fade != null) return;
        final want = _wantedFilters();
        if (want.length == _voiceFilters.length && want.containsAll(_voiceFilters)) {
          if (_so.getIsValidVoiceHandle(handle)) {
            _setParams(source, handle);
            _applyVolume();
          }
          return;
        }
        final was = _isPlaying;
        final at = position;
        await _makeVoice(paused: !was, from: at);
      });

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
    await _cancelFade();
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
    _gone = 0;
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!_isPlaying) return;
      _position.add(position);
      // A voice that is gone without the end being reported (the sound device changed, the event was missed) would leave
      // the player silent for ever: after a moment the song counts as ended, so the next one starts.
      final h = _handle;
      if (h != null && !_switching && !_ending && _fade == null && !_so.getIsValidVoiceHandle(h)) {
        if (++_gone >= 3) {
          _gone = 0;
          PlaybackLog.add('studio engine: the voice vanished without an end event; going on to the next song');
          _finished();
        }
      } else {
        _gone = 0;
      }
    });
  }

  @override
  Future<void> play() async {
    final h = _handle;
    if (h == null) return;
    await _takeFocus();
    if (!_so.getIsValidVoiceHandle(h)) return;
    _so.setPause(h, false);
    final fh = _fadeHandle;
    if (fh != null && _so.getIsValidVoiceHandle(fh)) _so.setPause(fh, false);
    _isPlaying = true;
    _playing.add(true);
    _startTicker();
  }

  @override
  Future<void> pause() async {
    final h = _handle;
    if (h != null && _so.getIsValidVoiceHandle(h)) _so.setPause(h, true);
    final fh = _fadeHandle;
    if (fh != null && _so.getIsValidVoiceHandle(fh)) _so.setPause(fh, true);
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
    // Fading: the next song takes over now, and it is the one that is sought.
    if (_fade != null) await _finishFade();
    final h = _handle;
    if (h != null && _so.getIsValidVoiceHandle(h)) _so.seek(h, position);
    _position.add(position);
  }

  @override
  Future<void> setVolume(double volume) async {
    _volume = volume.clamp(0.0, 1.0);
    _applyVolume();
  }

  double get _headroom => math.pow(10, -studioBassHeadroomDb(_bass) / 20).toDouble();

  void _applyVolume() {
    final h = _handle;
    if (_fade != null) {
      _applyFadeVolumes();
      return;
    }
    if (h != null && _so.getIsValidVoiceHandle(h)) _so.setVolume(h, _volume * _preamp * _headroom);
  }

  @override
  Future<void> setSpeed(double speed) async {
    _speed = speed.clamp(0.5, 2.0);
    final h = _handle;
    if (h != null && _so.getIsValidVoiceHandle(h)) _so.setRelativePlaySpeed(h, _speed);
    final fh = _fadeHandle;
    if (fh != null && _so.getIsValidVoiceHandle(fh)) _so.setRelativePlaySpeed(fh, _speed);
  }

  @override
  bool get supportsCrossfade => true;

  /// Fades into [filePath]: it plays on its own voice, rising as the song playing falls (together they stay as loud as one),
  /// and when the song playing is about to end (or at once when [immediate]) the fade starts. The answer comes when it is over.
  @override
  Future<bool> crossfadeTo(String filePath, Duration length, {bool immediate = false}) async {
    if (_fade != null || length <= Duration.zero || _source == null || _handle == null) return false;
    final done = Completer<bool>();
    _fade = done;
    _fadePath = filePath;
    _t = 0;
    AudioSource? next;
    Future<bool> giveUp() async {
      if (next != null) {
        try {
          await _so.disposeSource(next);
        } catch (_) {}
      }
      if (identical(_fade, done)) _fade = null;
      if (!done.isCompleted) done.complete(false);
      return false;
    }

    try {
      await _ready();
      next = await _so.loadFile(filePath, mode: LoadMode.disk);
    } catch (_) {
      return giveUp();
    }
    if (!identical(_fade, done)) return giveUp();
    // Timed to the end of the song playing: wait if there is time to spare, shorten the fade if loading took too long.
    var fadeLength = length;
    final source = _source;
    if (!immediate && source != null) {
      final total = _so.getLength(source);
      if (total > Duration.zero) {
        final remaining = total - position;
        if (remaining > length + const Duration(milliseconds: 80)) {
          await Future<void>.delayed(remaining - length);
          if (!identical(_fade, done) || _source != source) return giveUp();
        } else if (remaining < length) {
          fadeLength = remaining > const Duration(milliseconds: 200) ? remaining : const Duration(milliseconds: 200);
        }
      }
    }
    try {
      final handle = await _playOn(next, volume: 0);
      if (!identical(_fade, done)) {
        await _so.stop(handle);
        return giveUp();
      }
      _fadeSource = next;
      _fadeHandle = handle;
      if (_isPlaying) _so.setPause(handle, false);
    } catch (_) {
      return giveUp();
    }
    const tick = Duration(milliseconds: 50);
    final step = tick.inMilliseconds / fadeLength.inMilliseconds;
    _ramp = Timer.periodic(tick, (timer) {
      // While paused the fade waits where it is.
      if (!_isPlaying) return;
      _t = math.min(1.0, _t + step);
      if (_t >= 1.0) {
        timer.cancel();
        unawaited(_finishFade());
      } else {
        _applyFadeVolumes();
      }
    });
    return done.future;
  }

  /// Equal power: the two voices together stay as loud as one.
  void _applyFadeVolumes() {
    final base = _volume * _preamp * _headroom;
    final out = _handle, into = _fadeHandle;
    try {
      if (out != null && _so.getIsValidVoiceHandle(out)) _so.setVolume(out, base * math.cos(_t * math.pi / 2));
      if (into != null && _so.getIsValidVoiceHandle(into)) _so.setVolume(into, base * math.sin(_t * math.pi / 2));
    } catch (_) {
      // A voice that just ended.
    }
  }

  /// The next song takes over: the old voice and its source go, the new one is the song now.
  Future<void> _finishFade() async {
    final fade = _fade, handle = _fadeHandle, source = _fadeSource, path = _fadePath;
    if (fade == null || handle == null || source == null) return;
    _ramp?.cancel();
    _ramp = null;
    final oldHandle = _handle, oldSource = _source;
    _source = source;
    _handle = handle;
    _fade = null;
    _fadeHandle = null;
    _fadeSource = null;
    _fadePath = null;
    _t = 0;
    _applyVolume();
    _watchEnd(source, handle);
    PlaybackLog.add('studio engine: the fade is done, the next song takes over');
    try {
      _duration.add(_so.getLength(source));
    } catch (_) {}
    _advanced.add(path);
    if (!fade.isCompleted) fade.complete(true);
    try {
      if (oldHandle != null && _so.getIsValidVoiceHandle(oldHandle)) await _so.stop(oldHandle);
      if (oldSource != null) await _so.disposeSource(oldSource);
    } catch (_) {
      // Already gone.
    }
  }

  /// Forgets a fade that has not finished: its voice and source go, the song playing goes back to full volume.
  Future<void> _cancelFade() async {
    _ramp?.cancel();
    _ramp = null;
    final fade = _fade, handle = _fadeHandle, source = _fadeSource;
    _fade = null;
    _fadeHandle = null;
    _fadeSource = null;
    _fadePath = null;
    _t = 0;
    if (fade == null) return;
    try {
      if (handle != null && _so.getIsValidVoiceHandle(handle)) await _so.stop(handle);
      if (source != null) await _so.disposeSource(source);
    } catch (_) {
      // Already gone.
    }
    if (!fade.isCompleted) fade.complete(false);
    _applyVolume();
  }

  /// The five bands the equalizer page starts with (the same anchors as its presets).
  @override
  Future<EqBands?> equalizerBands() async => const EqBands(minDb: -12, maxDb: 12, centersHz: [60, 230, 910, 3600, 14000]);

  @override
  Future<void> setEqualizer({required bool enabled, required List<double> gains}) async {
    _bandOn = enabled;
    _bandHz = const [60, 230, 910, 3600, 14000];
    _bandDb = [...gains];
    try {
      await _refreshEffects();
    } catch (_) {
      // The equalizer is kept; it is applied when the next song starts.
    }
  }

  /// Turning the sound down lowers the volume; turning it up (up to +6 dB here) raises it past 1.
  @override
  Future<void> setPreamp(double db) async {
    _preamp = math.pow(10, db.clamp(-24.0, 6.0) / 20).toDouble();
    _applyVolume();
  }

  @override
  int? get audioSessionId => null;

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
    _tenOn = enabled;
    _tenHz = [...centersHz];
    _tenDb = [...gains];
    _limiter = limiter;
    _compressor = compressor;
    try {
      await _refreshEffects();
      _trueActive = true;
    } catch (_) {
      _trueActive = false;
    }
    return _trueActive ?? false;
  }

  @override
  Future<SoundEffectsWork> soundEffectsAvailable() async => (bass: true, width: false, reverb: true);

  /// Bass boost and the room sound work here; the stereo width does not (it is refused when asked for).
  @override
  Future<SoundEffectsWork> setSoundEffects({required int bass, required int width, int reverb = 0}) async {
    _bass = bass;
    _room = reverb;
    try {
      await _refreshEffects();
    } catch (_) {
      return (bass: bass == 0, width: width == 0, reverb: reverb == 0);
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
