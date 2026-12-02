import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../audio/audio_backend.dart';
import '../playback_engine.dart';
import 'equalizer_controller.dart' show EqStore;

/// Android's own bass boost and stereo width for the music on this phone. They are kept apart from the
/// equalizer: with both at 0, nothing is attached to the sound and the equalizer, compressor and
/// everything else work exactly as they did. Each is a strength from 0 to 100 percent.
class SoundEffectsController extends ChangeNotifier {
  SoundEffectsController({required AudioBackend backend, required EqStore store})
      : _backend = backend,
        _store = store;

  final AudioBackend _backend;
  final EqStore _store;

  static const _key = 'sound_effects';

  int _bass = 0;
  int _width = 0;
  bool _started = false;
  bool _applied = false;
  SoundEffectsWork _available = (bass: true, width: true);
  SoundEffectsWork _works = (bass: true, width: true);

  /// Strength in percent, 0 is off.
  int get bass => _bass;
  int get width => _width;

  /// Whether this phone has the effect at all (true until it has been asked).
  bool get bassAvailable => _available.bass;
  bool get widthAvailable => _available.width;

  /// False when the effect is on but the phone refused it.
  bool get bassWorks => _works.bass;
  bool get widthWorks => _works.width;

  /// Reads what was kept and asks the phone what it has. Nothing is attached to the sound unless one
  /// of the strengths is above 0.
  Future<void> init() async {
    if (_started) return;
    _started = true;
    try {
      final j = jsonDecode(await _store.read(_key) ?? '{}');
      if (j is Map) {
        _bass = _percent(j['bass']);
        _width = _percent(j['width']);
      }
    } catch (_) {
      // Both off.
    }
    try {
      _available = await _backend.soundEffectsAvailable();
    } catch (_) {
      _available = (bass: false, width: false);
    }
    if (_bass > 0 || _width > 0) await _apply();
    notifyListeners();
  }

  static int _percent(Object? v) => v is num ? v.round().clamp(0, 100) : 0;

  /// Applies them again (a song may have been loaded since). Does nothing while both are off and none
  /// was ever on.
  Future<void> reapply() async {
    if (_bass > 0 || _width > 0 || _applied) await _apply();
  }

  Future<void> _apply() async {
    try {
      _works = await _backend.setSoundEffects(bass: _bass * 10, width: _width * 10);
      _applied = _bass > 0 || _width > 0;
    } catch (_) {
      _works = (bass: _bass == 0, width: _width == 0);
    }
    notifyListeners();
  }

  Future<void> _save() async {
    try {
      await _store.write(_key, jsonEncode({'bass': _bass, 'width': _width}));
    } catch (_) {
      // Used as asked; only not remembered.
    }
  }

  Future<void> setBass(int percent) async {
    _bass = percent.clamp(0, 100);
    notifyListeners();
    await _apply();
  }

  Future<void> setWidth(int percent) async {
    _width = percent.clamp(0, 100);
    notifyListeners();
    await _apply();
  }

  /// Keeps what is set (called when a slider is let go).
  Future<void> commit() => _save();

  /// Both off.
  Future<void> reset() async {
    _bass = 0;
    _width = 0;
    notifyListeners();
    await _apply();
    await _save();
  }
}

/// Applies the effects again each time music begins (the sound's session only exists then).
StreamSubscription<void> applyEffectsWhenMusicBegins(SoundEffectsController effects, PlaybackEngine music) {
  var playing = false;
  return music.states.listen((s) {
    if (s.isPlaying && !playing) {
      unawaited(effects.reapply().catchError((Object _) {}));
    }
    playing = s.isPlaying;
  });
}
