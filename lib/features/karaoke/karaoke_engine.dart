/// What plays a MIDI file: the synthesizer and the player that go through the soundfont. The screen talks to this, so
/// it can be tried in tests without a phone.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_midi_pro/flutter_midi_pro.dart';

import 'soundfont_store.dart';

/// Where the player is.
class KaraokeState {
  const KaraokeState({this.playing = false, this.done = false, this.tick = 0, this.totalTicks = 0});

  final bool playing;

  /// The song has played to its end.
  final bool done;
  final int tick;
  final int totalTicks;
}

abstract class KaraokeEngine {
  /// Makes the synthesizer ready with the sounds of [choice]. Throws a [KaraokeException] with a plain reason.
  Future<void> prepare(SoundfontChoice choice);

  /// Loads a song (the bytes of the file), ready to play from its start.
  Future<void> load(Uint8List midi);
  Future<void> play();
  Future<void> pause();
  Future<void> stop();
  Future<void> seek(int tick);

  /// 1 is the speed of the file; 0.5 half, 2 double. The pitch stays.
  Future<void> setTempo(double factor);

  /// How loud the synthesizer is (a multiplier: 1 is its own level, more is louder). Kept across songs.
  Future<void> setGain(double gain);
  Future<KaraokeState> state();

  /// Lets the audio go (when the screen is left).
  Future<void> release();
}

class KaraokeException implements Exception {
  const KaraokeException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The phone: FluidSynth through `flutter_midi_pro`.
class MidiProEngine implements KaraokeEngine {
  final _midi = MidiPro();
  int? _soundfont;
  String? _prepared;
  double _gain = 1;

  /// Where the song was paused, so that play carries on from there (the synthesizer's own play after a pause
  /// starts the song over). Null when the song is not paused.
  int? _pausedAt;

  @override
  Future<void> prepare(SoundfontChoice choice) async {
    if (_prepared == choice.key && _soundfont != null) return;
    try {
      if (!_midi.isInitialized) await _midi.init(sampleRate: 44100, bufferSize: 256, polyphony: 96);
      final old = _soundfont;
      if (old != null) {
        _soundfont = null;
        _prepared = null;
        await _midi.unloadSoundfont(old);
      }
      if (choice.kind == SoundfontKind.bundled) {
        _soundfont = await _midi.loadSoundfontAsset(assetPath: bundledSoundfontAsset);
      } else {
        final path = choice.path;
        if (path == null || !File(path).existsSync()) throw const KaraokeException('That soundfont file is not there any more.');
        _soundfont = await _midi.loadSoundfontFile(filePath: path);
      }
      _prepared = choice.key;
      // The synthesizer starts again at its own level when it is started again.
      await _midi.setMasterGain(_gain);
    } on KaraokeException {
      rethrow;
    } catch (e) {
      throw KaraokeException('The sounds could not be loaded ($e).');
    }
  }

  @override
  Future<void> load(Uint8List midi) async {
    final sf = _soundfont;
    if (sf == null) throw const KaraokeException('The sounds are not loaded yet.');
    _pausedAt = null;
    await _midi.loadMidiData(data: midi, sfId: sf);
  }

  @override
  Future<void> play() async {
    final at = _pausedAt;
    _pausedAt = null;
    if (at != null && at > 0) await _midi.seekMidi(at);
    await _midi.playMidi();
  }

  @override
  Future<void> pause() async {
    int? at;
    try {
      at = (await _midi.getMidiPlayerState()).currentTick;
    } catch (_) {}
    await _midi.pauseMidi();
    _pausedAt = at;
  }

  @override
  Future<void> stop() async {
    _pausedAt = null;
    await _midi.stopMidi();
  }

  @override
  Future<void> seek(int tick) async {
    // Moving a paused song: it carries on from the new place.
    if (_pausedAt != null) _pausedAt = tick;
    await _midi.seekMidi(tick);
  }

  @override
  Future<void> setTempo(double factor) => _midi.setMidiTempo(factor);

  @override
  Future<void> setGain(double gain) async {
    _gain = gain.clamp(0.0, 8.0);
    if (_midi.isInitialized) await _midi.setMasterGain(_gain);
  }

  @override
  Future<KaraokeState> state() async {
    final s = await _midi.getMidiPlayerState();
    // The synthesizer's pause is a stop, and it calls a stopped song "done": a paused song is not done.
    final paused = _pausedAt;
    if (paused != null) return KaraokeState(playing: false, done: false, tick: paused, totalTicks: s.totalTicks);
    return KaraokeState(
      playing: s.status == MidiPlayerStatus.playing,
      done: s.status == MidiPlayerStatus.done,
      tick: s.currentTick,
      totalTicks: s.totalTicks,
    );
  }

  @override
  Future<void> release() async {
    try {
      if (_midi.isInitialized) {
        await _midi.stopMidi();
        await _midi.dispose();
      }
    } catch (_) {}
    _soundfont = null;
    _prepared = null;
  }
}
