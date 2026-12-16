/// One song being played in the karaoke player: starts it, follows where it is, and does what the buttons ask (play,
/// seek, tempo, key). It knows nothing of the screen.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'karaoke_engine.dart';
import 'melody_memory.dart';
import 'midi_file.dart';
import 'soundfont_store.dart';
import '../tv/tv_log.dart';

/// Settings > Karaoke keeps playing when the phone is locked (off: the song waits).
const karaokeWhenLockedKey = 'karaoke_play_locked';

class KaraokeSession extends ChangeNotifier {
  /// [melody]: how loud the guide melody is, 0 to 100 % (null: as the setting says, read as the song starts). [song]: where the
  /// song is, to use the melody instruments chosen for it (read as it starts too).
  KaraokeSession({required this.engine, required this.file, this.pollEvery = const Duration(milliseconds: 60), int? melody, this.song})
      : melodyLevel = melody ?? 100,
        _melodyAsSet = melody == null,
        melodyChannels = file.melody.channels;

  final String? song;
  final bool _melodyAsSet;

  final KaraokeEngine engine;
  final MidiFile file;
  final Duration pollEvery;

  bool loading = true;
  String? error;
  bool playing = false;
  bool done = false;
  int tick = 0;

  /// 1 is the speed of the file.
  double tempo = 1;

  /// Semitones the song is moved (-6 to 6).
  int key = 0;

  /// How loud the guide melody (the instrument that plays the tune that is sung) is, in % of the song's own (0: off, the singer
  /// carries the tune alone).
  int melodyLevel;

  /// The melody is heard at all.
  bool get melodyOn => melodyLevel > 0;

  /// The instruments that are the melody: the song's own guess, or those chosen for it.
  Set<int> melodyChannels;

  /// Whether the song has a melody that can be turned off.
  bool get hasMelody => melodyChannels.isNotEmpty;

  /// The file as it is played now: at its key. How loud the melody is, is told to the engine live (see [_level]): no gap.
  Uint8List get _playing => file.render(key: key);

  /// Tells the engine how loud the melody instruments play.
  Future<void> _level() async {
    if (hasMelody) await engine.setChannelLevel(melodyChannels, melodyLevel);
  }

  /// The part that plays over and over (both set), in ticks.
  int? loopFrom;
  int? loopTo;

  /// When the song last jumped back to the start of the part: what the player says just after may still be from before.
  DateTime? _jumped;

  Timer? _timer;

  /// The song was paused by the owner: what the synthesizer says is not believed meanwhile (its pause is a stop, which it
  /// reports as the song being done, and play would then start the song over).
  bool _paused = false;
  bool _gone = false;
  bool _busy = false;

  /// How loud the songs are, 0 to 1 (the middle is the usual level). A synthesizer is quieter than recorded music, so
  /// the usual level is already louder than the synthesizer's own; the top is four times that.
  double volume = defaultVolume;
  static const defaultVolume = 0.5;
  static const volumeKey = 'karaoke_volume';

  /// A share of [volume] the songs are held to (1: none), e.g. the party's quiet hours.
  double limit = 1;

  /// A song written louder than usual is played this much quieter (1: as written; see MidiFile.evenGain and the setting).
  double _even = 1;

  /// Holds the songs to [value] of their volume from now on.
  Future<void> applyLimit(double value) async {
    limit = value.clamp(0.0, 1.0);
    if (!loading && error == null) await engine.setGain(gainOf(volume) * limit * _even);
  }

  /// What the synthesizer is asked for at a volume.
  static double gainOf(double volume) => volume.clamp(0.0, 1.0) * 4.0;

  static const tempoLow = 0.5;
  static const tempoHigh = 2.0;
  static const keyMost = 6;

  /// Makes the sounds ready, loads the song and starts it (from [fromTick], with the speed that is set).
  Future<void> start(SoundfontChoice choice, {int fromTick = 0}) async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      try {
        volume = ((await SharedPreferences.getInstance()).getDouble(volumeKey) ?? defaultVolume).clamp(0.0, 1.0);
      } catch (_) {}
      if (_melodyAsSet) melodyLevel = await melodyAtStart() ? 100 : 0;
      _even = await evenLoudness() ? file.evenGain : 1.0;
      if (song case final path?) {
        if (await MelodyMemory.recall(path) case final chosen?) melodyChannels = chosen;
      }
      // Closed while it was being got ready: it must not start playing behind what came after it.
      if (_gone) return;
      await engine.prepare(choice);
      if (_gone) return;
      await engine.setGain(gainOf(volume) * limit * _even);
      if (_gone) return;
      await engine.load(_playing);
      if (_gone) return;
      await _level();
      if (tempo != 1) await engine.setTempo(tempo);
      if (fromTick > 0) {
        await engine.seek(fromTick);
        tick = fromTick;
      }
      if (_gone) return;
      await engine.play();
      if (_gone) return;
      playing = true;
      _paused = false;
      _poll();
    } on KaraokeException catch (e) {
      error = e.message;
      logProblem('karaoke: starting a song', e.message);
    } catch (e) {
      error = 'The song could not be played ($e).';
      logProblem('karaoke: starting a song', e);
    }
    loading = false;
    if (!_gone) notifyListeners();
  }

  void _poll() {
    _timer?.cancel();
    _timer = Timer.periodic(pollEvery, (_) => refresh());
  }

  /// Asks the player where it is.
  Future<void> refresh() async {
    if (_gone || _busy || _paused || loading || error != null) return;
    _busy = true;
    try {
      final s = await engine.state();
      if (_gone || _paused) return;
      if (await _looped(s)) return;
      final ended = s.done && !done;
      if (s.tick != tick || s.playing != playing || s.done != done) {
        tick = s.tick;
        playing = s.playing;
        done = s.done;
        if (ended) tick = file.totalTicks;
        notifyListeners();
      }
    } catch (e) {
      logProblem('karaoke: reading where the song is', e);
      // The player went away (the screen is closing).
    } finally {
      _busy = false;
    }
  }

  /// At the end of the part being practised the song goes back to the start of it.
  Future<bool> _looped(KaraokeState s) async {
    final from = loopFrom, to = loopTo;
    if (from == null || to == null || (s.tick < to && !s.done)) return false;
    final last = _jumped;
    if (last != null && DateTime.now().difference(last) < const Duration(milliseconds: 800)) return true;
    _jumped = DateTime.now();
    if (s.done) {
      await engine.stop();
      await engine.play();
      playing = true;
    }
    await engine.seek(from);
    tick = from;
    done = false;
    if (!_gone) notifyListeners();
    return true;
  }

  /// The part to practise starts with the line being sung (a beat before it).
  void loopFromHere() {
    final i = file.lines.lastIndexWhere((l) => l.tick - file.ppq <= tick);
    loopFrom = i < 0 ? tick : (file.lines[i].tick - file.ppq).clamp(0, file.totalTicks);
    if ((loopTo ?? file.totalTicks) <= loopFrom!) loopTo = null;
    notifyListeners();
  }

  /// The part to practise ends with the line being sung. With no start chosen it is from the start of the song.
  void loopToHere() {
    var end = tick;
    final i = file.lines.lastIndexWhere((l) => l.tick <= tick);
    if (i >= 0) {
      final last = file.lines[i].words.last.tick;
      final next = i + 1 < file.lines.length ? file.lines[i + 1].tick : file.totalTicks;
      // Until the next line is near, but not through a long pause after this one, and never in the middle of it.
      final stop = [next - file.ppq ~/ 2, last + file.ppq * 4].reduce((a, b) => a < b ? a : b);
      final least = last + file.ppq ~/ 2;
      end = [tick, stop, least < next ? least : next].reduce((a, b) => a > b ? a : b);
    }
    end = end.clamp(0, file.totalTicks);
    loopFrom ??= 0;
    if (end <= loopFrom!) loopFrom = 0;
    if (file.secondsAt(end) - file.secondsAt(loopFrom!) < 1) return notifyListeners();
    loopTo = end;
    notifyListeners();
  }

  void clearLoop() {
    loopFrom = null;
    loopTo = null;
    notifyListeners();
  }

  Future<void> togglePlay() async {
    if (loading || error != null) return;
    if (playing) {
      _paused = true;
      await engine.pause();
      playing = false;
    } else {
      if (done) {
        await engine.stop();
        done = false;
        tick = 0;
      }
      _paused = false;
      await engine.play();
      playing = true;
    }
    notifyListeners();
  }

  /// Back to the start, stopped.
  Future<void> stop() async {
    if (loading || error != null) return;
    await engine.stop();
    playing = false;
    done = false;
    tick = 0;
    notifyListeners();
  }

  Future<void> seekTo(int target) async {
    if (loading || error != null) return;
    final t = target.clamp(0, file.totalTicks);
    await engine.seek(t);
    tick = t;
    done = false;
    notifyListeners();
  }

  /// Skips [seconds] (negative: back).
  Future<void> skip(double seconds) => seekTo(file.tickAt(file.secondsAt(tick) + seconds));

  Future<void> setVolume(double v) async {
    volume = v.clamp(0.0, 1.0);
    notifyListeners();
    try {
      await (await SharedPreferences.getInstance()).setDouble(volumeKey, volume);
    } catch (_) {}
    if (!loading && error == null) await engine.setGain(gainOf(volume) * limit * _even);
  }

  Future<void> setTempo(double factor) async {
    tempo = factor.clamp(tempoLow, tempoHigh);
    notifyListeners();
    if (!loading && error == null) await engine.setTempo(tempo);
  }

  /// Moves the song to another key: the file is loaded again, shifted, and goes on from where it was.
  Future<void> setKey(int semitones) async {
    final n = semitones.clamp(-keyMost, keyMost);
    if (n == key) return;
    key = n;
    notifyListeners();
    await _reload('The key could not be changed');
  }

  /// How loud the guide melody is (0 to 100 %): changed live, the song goes on without a gap.
  Future<void> setMelodyLevel(int level) async {
    level = level.clamp(0, 100);
    if (level == melodyLevel || !hasMelody) return;
    melodyLevel = level;
    notifyListeners();
    await _liveLevel();
  }

  /// Which instruments are the melody (chosen by hand for this song): the others go back to full, live.
  Future<void> setMelodyChannels(Set<int> channels) async {
    melodyChannels = {...channels};
    notifyListeners();
    await _liveLevel();
  }

  Future<void> _liveLevel() async {
    if (loading || error != null) return;
    try {
      await engine.setChannelLevel(melodyChannels, melodyLevel);
    } catch (e) {
      logProblem('karaoke: the melody level', e);
    }
  }

  /// Loads the song again as it is to be played now (key, melody) and goes on from where it was.
  Future<void> _reload(String failure) async {
    if (loading || error != null) return;
    final at = tick;
    final wasPlaying = playing;
    try {
      await engine.load(_playing);
      await _level();
      await engine.setTempo(tempo);
      if (at > 0) await engine.seek(at);
      if (wasPlaying) await engine.play();
    } catch (e) {
      error = '$failure ($e).';
      logProblem('karaoke: playing the song again', e);
      notifyListeners();
    }
  }

  /// The line that is being sung (or the next to be, before the first), or -1 before any.
  int get lineIndex {
    var at = -1;
    for (var i = 0; i < file.lines.length; i++) {
      // A line shows a little before its first word, to be read in time.
      if (file.lines[i].tick - file.ppq <= tick) {
        at = i;
      } else {
        break;
      }
    }
    return at;
  }

  @override
  void dispose() {
    _gone = true;
    _timer?.cancel();
    super.dispose();
  }
}
