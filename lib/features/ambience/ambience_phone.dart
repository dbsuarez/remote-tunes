/// The playing phone's side of Ambience Mode: the SoLoud engine, the sound files and the settings.
/// Phone only (files and native audio).
library;

import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:audio_session/audio_session.dart';
import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:path/path.dart' as p;

import '../../data/repositories/settings_repository.dart';
import 'ambience_beats.dart';
import 'ambience_controller.dart';
import 'ambience_journey.dart';
import 'ambience_journey_render.dart';
import 'ambience_noise.dart';
import 'ambience_tones.dart';

class SoLoudAmbienceEngine implements AmbienceEngine {
  final _voices = <String, ({AudioSource source, SoundHandle handle})>{};
  StreamSubscription<AudioInterruptionEvent>? _interruptions;
  Future<void>? _starting;
  StreamSubscription<void>? _unplugged;
  bool _paused = false;

  /// Called when the sound should be paused properly: headphones pulled out (it must not carry on out
  /// loud), or another player taking over for good.
  Future<void> Function()? onMustPause;
  bool _interrupted = false;

  /// Files bigger than this are read from storage as they play, so a dozen long recordings do not
  /// fill the memory.
  static const _keepInMemory = 1536 * 1024;

  /// Fades each volume change, so sliders do not crackle.
  static const _glide = Duration(milliseconds: 150);

  /// Starting or cutting a pure tone at once clicks, so tones fade in and out.
  static const _beatFade = Duration(milliseconds: 2500);

  /// Voices fading out, to be let go when silent; and the engine, once the last one is.
  final _fading = <String, ({Timer timer, AudioSource source, SoundHandle handle})>{};
  Timer? _release;

  SoLoud get _so => SoLoud.instance;

  Future<void> _ready() => _starting ??= () async {
        try {
          if (!_so.isInitialized) await _so.init();
        } catch (_) {
          _starting = null;
          rethrow;
        }
      }();

  /// Asks Android for the sound, and listens for calls and other apps taking it.
  Future<void> _takeFocus() async {
    try {
      final session = await AudioSession.instance;
      await session.setActive(true);
      _interruptions ??= session.interruptionEventStream.listen((e) {
        // Quiet notification sounds play over it; calls and other players pause it.
        if (e.type == AudioInterruptionType.duck) return;
        if (e.begin && e.type == AudioInterruptionType.unknown) {
          unawaited(onMustPause?.call());
          return;
        }
        _interrupted = e.begin;
        _setAll(e.begin || _paused);
      });
      _unplugged ??= session.becomingNoisyEventStream.listen((_) => unawaited(onMustPause?.call()));
    } catch (_) {
      // Plays without it.
    }
  }

  void _setAll(bool paused) {
    for (final v in _voices.values) {
      if (_so.getIsValidVoiceHandle(v.handle)) _so.setPause(v.handle, paused);
    }
  }

  /// Told when a voice that does not loop has played to its end.
  void Function(String id)? _ended;

  @override
  set onEnded(void Function(String id)? listener) => _ended = listener;

  @override
  Future<void> setLooping(String id, bool loop) async {
    final v = _voices[id];
    if (v != null && _so.getIsValidVoiceHandle(v.handle)) _so.setLooping(v.handle, loop);
  }

  @override
  Duration? left(String id) {
    final v = _voices[id];
    if (v == null || !_so.getIsValidVoiceHandle(v.handle)) return null;
    final left = _so.getLength(v.source) - _so.getPosition(v.handle);
    return left.isNegative ? Duration.zero : left;
  }

  @override
  Future<void> start(String id, String path, double volume, {bool loop = true}) async {
    _release?.cancel();
    _release = null;
    await _ready();
    await stop(id);
    // The same file must be let go before it is loaded again.
    await _drop(id);
    final long = await File(path).length() > _keepInMemory;
    final source = await _so.loadFile(path, mode: long ? LoadMode.disk : LoadMode.memory);
    await _takeFocus();
    final fade = isAmbienceTone(id);
    // Heard also when looping is switched off later, so it is always listened to.
    unawaited(source.allInstancesFinished.first.then((_) {
      if (_voices[id]?.source == source) _ended?.call(id);
    }).catchError((Object _) {}));
    final handle = await _so.play(source, volume: fade ? 0 : volume, looping: loop, paused: _paused || _interrupted);
    if (fade) _so.fadeVolume(handle, volume, _beatFade);
    // A sleeping child's sound must not be dropped when many play at once.
    _so.setProtectVoice(handle, true);
    _voices[id] = (source: source, handle: handle);
  }

  @override
  Future<({double rms, double peak})?> measure(String path) async {
    await _ready();
    // Points spread evenly through the whole file are enough to tell how loud it is.
    final samples = await _so.readSamplesFromFile(path, 60000);
    var sum = 0.0, peak = 0.0;
    var n = 0;
    for (final v in samples) {
      if (!v.isFinite) continue;
      sum += v * v;
      if (v.abs() > peak) peak = v.abs();
      n++;
    }
    return n == 0 ? null : (rms: sqrt(sum / n), peak: peak);
  }

  @override
  Future<void> setVolume(String id, double volume) async {
    final v = _voices[id];
    if (v == null || !_so.getIsValidVoiceHandle(v.handle)) return;
    _so.fadeVolume(v.handle, volume, _glide);
  }

  @override
  Future<void> stop(String id) async {
    final v = _voices.remove(id);
    if (v == null) return;
    // Only a voice that is heard needs to fade; a paused one just goes.
    if (isAmbienceTone(id) && !_paused && !_interrupted && _so.getIsValidVoiceHandle(v.handle)) {
      _so.fadeVolume(v.handle, 0, _beatFade);
      _fading[id] = (timer: Timer(_beatFade, () => unawaited(_drop(id))), source: v.source, handle: v.handle);
      return;
    }
    await _end(v.source, v.handle);
  }

  Future<void> _end(AudioSource source, SoundHandle handle) async {
    try {
      await _so.stop(handle);
      await _so.disposeSource(source);
    } catch (_) {}
  }

  /// Lets a fading voice go now.
  Future<void> _drop(String id) async {
    final v = _fading.remove(id);
    if (v == null) return;
    v.timer.cancel();
    await _end(v.source, v.handle);
  }

  @override
  Future<void> setPaused(bool paused) async {
    _paused = paused;
    if (!paused) {
      _interrupted = false;
      if (_voices.isNotEmpty) await _takeFocus();
    }
    _setAll(paused);
  }

  @override
  Future<void> stopAll() async {
    for (final id in _voices.keys.toList()) {
      await stop(id);
    }
    _paused = false;
    _interrupted = false;
    await _interruptions?.cancel();
    _interruptions = null;
    await _unplugged?.cancel();
    _unplugged = null;
    // The engine is let go, so it uses no battery while silent (after anything fading has faded).
    _release?.cancel();
    _release = null;
    if (_fading.isEmpty) {
      await _letGo();
    } else {
      _release = Timer(_beatFade + const Duration(milliseconds: 100), () => unawaited(_letGo()));
    }
  }

  Future<void> _letGo() async {
    for (final id in _fading.keys.toList()) {
      await _drop(id);
    }
    if (_starting != null) {
      _starting = null;
      try {
        _so.deinit();
      } catch (_) {}
    }
  }
}

/// Copies of the owner's files, and the noise made on first use, in the app's own folder.
class PhoneAmbienceFiles implements AmbienceFiles, JourneyStorage {
  PhoneAmbienceFiles(this.directory);

  final Future<Directory> Function() directory;

  Future<Directory> _dir() async {
    final d = await directory();
    await d.create(recursive: true);
    return d;
  }

  @override
  Future<String?> pathFor(String soundId, String? saved) async {
    final journey = _journeyOf(soundId, saved);
    if (journey != null) return _journeyFile(journey, _journeyToneOf(saved));
    final dir = await _dir();
    final own = ToneSpec.parse(saved);
    if (own != null) return _made(dir, _toneFile(own), () => toneWav(own));
    if (saved != null) {
      final f = File(p.join(dir.path, saved));
      return await f.exists() ? f.path : null;
    }
    final color = noiseColorOf(soundId);
    if (color != null) return _made(dir, 'noise_${color.name}_1.wav', () => noiseWav(color));
    final beat = ambienceBeats[soundId];
    if (beat != null) return _made(dir, '${soundId}_1.wav', () => beatWav(beat));
    final tone = builtInTone(soundId);
    if (tone != null) return _made(dir, '${soundId}_1.wav', () => toneWav(tone));
    return null;
  }

  @override
  Future<Uint8List?> read(String path) async {
    final f = File(path);
    return await f.exists() ? f.readAsBytes() : null;
  }

  // ------------------------------------------------------------------ journeys

  /// The most the made journeys may take together; the one unused longest goes first.
  static const journeyCapBytes = 800 * 1024 * 1024;

  /// The tone in what the controller asks for a journey with (`journey:binaural`, or with the definition of one
  /// of the owner's after it: `journey:binaural:<text>`).
  static JourneyTone _journeyToneOf(String? saved) =>
      JourneyToneX.parse(saved != null && saved.startsWith('journey:') ? saved.split(':')[1] : null);

  /// The journey being asked for: one that comes with the app, or one of the owner's from its definition.
  static Journey? _journeyOf(String soundId, String? saved) {
    final preset = journeyById(soundId);
    if (preset != null) return preset;
    final parts = saved?.split(':');
    if (parts == null || parts.length != 3 || parts[0] != 'journey') return null;
    final own = Journey.decode(parts[2]);
    return own != null && own.id == soundId ? own : null;
  }

  Future<Directory> _journeyDir() async {
    final d = Directory(p.join((await _dir()).path, 'journeys'));
    await d.create(recursive: true);
    return d;
  }

  /// The file of a journey for a tone, made if it is not there.
  Future<String> _journeyFile(Journey journey, JourneyTone tone, {void Function(double progress)? onProgress}) async {
    final path = p.join((await _journeyDir()).path, '${journey.keyFor(tone)}.wav');
    await renderJourney(journey, tone, path, onProgress: onProgress);
    try {
      await File(path).setLastModified(DateTime.now()); // used just now
    } catch (_) {}
    await _trimJourneys(keep: path);
    return path;
  }

  @override
  Future<void> prepare(String soundId, String? saved, void Function(double progress) onProgress) async {
    final journey = _journeyOf(soundId, saved);
    if (journey == null) return;
    await _journeyFile(journey, _journeyToneOf(saved), onProgress: onProgress);
  }

  Future<List<File>> _journeyFiles() async {
    final dir = await _journeyDir();
    return [
      await for (final f in dir.list())
        if (f is File && f.path.endsWith('.wav')) f,
    ];
  }

  /// The made journeys: what each is, how big, and when it was last played (newest first).
  @override
  Future<List<MadeJourney>> list() async {
    final out = <MadeJourney>[];
    for (final f in await _journeyFiles()) {
      final name = p.basename(f.path);
      final known = madeJourneyOf(name);
      out.add(MadeJourney(
        file: name,
        name: known?.journey.name ?? 'Made by an older version',
        tone: known?.tone,
        bytes: await f.length(),
        used: await f.lastModified(),
      ));
    }
    out.sort((a, b) => b.used.compareTo(a.used));
    return out;
  }

  /// Takes away the chosen made journeys (they are made again when played).
  @override
  Future<void> delete(Iterable<String> files) async {
    final dir = await _journeyDir();
    for (final name in files) {
      // Only a file of the journeys folder, by its name.
      if (name != p.basename(name) || !name.endsWith('.wav')) continue;
      try {
        await File(p.join(dir.path, name)).delete();
      } catch (_) {}
    }
  }

  Future<void> _trimJourneys({required String keep}) async {
    final files = [for (final f in await _journeyFiles()) (file: f, size: await f.length(), used: (await f.lastModified()))];
    var total = files.fold<int>(0, (sum, f) => sum + f.size);
    files.sort((a, b) => a.used.compareTo(b.used));
    for (final f in files) {
      if (total <= journeyCapBytes) break;
      if (f.file.path == keep) continue;
      try {
        await f.file.delete();
        total -= f.size;
      } catch (_) {}
    }
  }

  static String _toneFile(ToneSpec spec) => 'tone_${spec.encode().substring(5).replaceAll(':', '_')}.wav';

  /// A file the app makes itself, on first use.
  Future<String> _made(Directory dir, String name, Uint8List Function() make) async {
    final f = File(p.join(dir.path, name));
    if (!await f.exists()) {
      final part = File('${f.path}.part');
      await part.writeAsBytes(await Isolate.run(make), flush: true);
      await part.rename(f.path);
    }
    return f.path;
  }

  @override
  Future<String> add(String soundId, String sourcePath) async {
    final dir = await _dir();
    final ext = p.extension(sourcePath).toLowerCase();
    // A new name each time: the old file may still be playing.
    final name = '${soundId}_${DateTime.now().millisecondsSinceEpoch}$ext';
    await File(sourcePath).copy(p.join(dir.path, name));
    return name;
  }

  @override
  Future<String> write(String name, Uint8List bytes) async {
    final dir = await _dir();
    final saved = '${name}_${DateTime.now().microsecondsSinceEpoch}.png';
    await File(p.join(dir.path, saved)).writeAsBytes(bytes, flush: true);
    return saved;
  }

  @override
  Future<void> remove(String saved) async {
    final tone = ToneSpec.parse(saved);
    try {
      await File(p.join((await _dir()).path, tone == null ? saved : _toneFile(tone))).delete();
    } catch (_) {}
  }
}

class SettingsAmbienceStore implements AmbienceStore {
  SettingsAmbienceStore(this.settings);

  final SettingsRepository settings;
  static const _key = 'ambience.v1';

  @override
  Future<String?> read() => settings.readValue(_key);
  @override
  Future<void> write(String value) => settings.writeValue(_key, value);
}
