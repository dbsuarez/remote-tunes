import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../audio/audio_backend.dart';
import '../playback_engine.dart';
import 'equalizer_controller.dart' show EqStore;

/// Android's own bass boost, stereo width and room sound (reverb) for the music on this phone. They are kept apart from the
/// equalizer: with both at 0, nothing is attached to the sound and the equalizer, compressor and
/// everything else work exactly as they did. Bass and width are a strength from 0 to 100 percent; the room
/// is one of [roomNames] (0 is no room).
class SoundEffectsController extends ChangeNotifier {
  SoundEffectsController({required AudioBackend backend, required EqStore store, this.rooms = true})
      : _backend = backend,
        _store = store;

  /// Whether the room sound is used. Only the studio engine's room works: Android's own does nothing on many phones, so
  /// with the usual engine the room is not sent (the choice is kept for when the studio engine is on).
  final bool rooms;

  final AudioBackend _backend;
  final EqStore _store;

  static const _key = 'sound_effects';

  int _bass = 0;
  int _width = 0;
  int _room = 0;
  bool _started = false;
  bool _applied = false;
  SoundEffectsWork _available = (bass: true, width: true, reverb: true);
  SoundEffectsWork _works = (bass: true, width: true, reverb: true);

  /// Strength in percent, 0 is off.
  int get bass => _bass;
  int get width => _width;

  /// The room sound: 0 none, then the names in [roomNames] (small room ... plate).
  int get room => _room;

  /// Names of the room sounds; the position is what is sent to the phone.
  static const roomNames = ['No room', 'Small room', 'Medium room', 'Large room', 'Medium hall', 'Large hall', 'Plate'];

  /// Whether this phone has the effect at all (true until it has been asked).
  bool get bassAvailable => _available.bass;
  bool get widthAvailable => _available.width;
  bool get roomAvailable => _available.reverb;

  /// False when the effect is on but the phone refused it.
  bool get bassWorks => _works.bass;
  bool get widthWorks => _works.width;
  bool get roomWorks => _works.reverb;

  /// Anything on at all.
  bool get anyOn => _bass > 0 || _width > 0 || (rooms && _room > 0);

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
        final r = j['reverb'];
        _room = r is num && r.round() >= 0 && r.round() < roomNames.length ? r.round() : 0;
      }
    } catch (_) {
      // Both off.
    }
    try {
      _available = await _backend.soundEffectsAvailable();
    } catch (_) {
      _available = (bass: false, width: false, reverb: false);
    }
    if (anyOn) await _apply();
    notifyListeners();
  }

  static int _percent(Object? v) => v is num ? v.round().clamp(0, 100) : 0;

  /// Applies them again (a song may have been loaded since). Does nothing while both are off and none
  /// was ever on.
  Future<void> reapply() async {
    if (anyOn || _applied) await _apply();
  }

  Future<void> _apply() async {
    try {
      _works = await _backend.setSoundEffects(bass: _bass * 10, width: _width * 10, reverb: rooms ? _room : 0);
      _applied = anyOn;
    } catch (_) {
      _works = (bass: _bass == 0, width: _width == 0, reverb: !rooms || _room == 0);
    }
    notifyListeners();
  }

  Future<void> _save() async {
    try {
      await _store.write(_key, jsonEncode({'bass': _bass, 'width': _width, 'reverb': _room}));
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

  Future<void> setRoom(int room) async {
    if (!rooms) return;
    _room = room.clamp(0, roomNames.length - 1);
    notifyListeners();
    await _apply();
    await _save();
  }

  /// Keeps what is set (called when a slider is let go).
  Future<void> commit() => _save();

  /// All off.
  Future<void> reset() async {
    _bass = 0;
    _width = 0;
    _room = 0;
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
