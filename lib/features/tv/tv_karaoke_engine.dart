/// The phone side: a [KaraokeEngine] whose sound is made by a TV. The karaoke player does not know the difference; it asks to play,
/// seek, change the speed, and reads where the TV says the song is. See docs/26_TV_MODE.md.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../karaoke/karaoke_engine.dart';
import '../karaoke/soundfont_store.dart';
import 'tv_link.dart';
import 'tv_protocol.dart';

class TvKaraokeEngine implements KaraokeEngine {
  TvKaraokeEngine(this.link) {
    _sub = link.messages.listen(_hear);
    _again = link.back.listen(_cameBack);
    unawaited(link.lost.then((_) => _gone()));
  }

  final TvLink link;
  late final StreamSubscription<Map<String, Object?>> _sub;
  late final StreamSubscription<bool> _again;

  // What the TV was asked, to ask it again after a break.
  Uint8List? _midi;
  bool _wantPlaying = false;
  double _tempo = 1;
  int _key = 0;
  double? _gain;

  /// The line to the TV broke and is there again.
  void _cameBack(bool sendSong) {
    final midi = _midi;
    if (midi == null) return;
    if (sendSong) {
      link.send(TvTo.load, {'bytes': base64.encode(midi)});
      link.send(TvTo.seek, {'tick': _state.tick});
    }
    link.send(TvTo.tempo, {'v': _tempo});
    link.send(TvTo.info, {'key': _key});
    if (_gain != null) link.send(TvTo.gain, {'v': _gain});
    if (!_state.done) link.send(_wantPlaying ? TvTo.play : TvTo.pause);
  }

  /// The name of the TV.
  String get tv => link.tv;

  /// For the next time (the four digits are not asked again).
  String get token => link.token;

  KaraokeState _state = const KaraokeState();
  Completer<void>? _loading;
  final _asks = StreamController<String>.broadcast();

  /// What the person pressed on the TV's remote that the phone must do (`TvFrom.ask`: next, previous, tempoUp, tempoDown, keyUp, keyDown).
  Stream<String> get asks => _asks.stream;

  /// Tells the TV what the party stage shows between songs (see `TvTo.party`).
  void tellParty(Map<String, Object?> what) => link.send(TvTo.party, what);

  Future<void> get lost => link.lost;
  bool get isLost => link.isLost;

  /// Connects to the TV (see [TvLink.connect]).
  static Future<TvKaraokeEngine> connect(String host, int port, {required String phoneName, String? pin, String? token}) async =>
      TvKaraokeEngine(await TvLink.connect(host, port, phoneName: phoneName, pin: pin, token: token));

  void _hear(Map<String, Object?> m) {
    switch (m['t']) {
      case TvFrom.state:
        _state = KaraokeState(playing: m['playing'] == true, done: m['done'] == true, tick: (m['tick'] as num?)?.toInt() ?? 0, totalTicks: (m['total'] as num?)?.toInt() ?? 0);
      case TvFrom.ask:
        final what = m['what'];
        if (what is String) _asks.add(what);
      case TvFrom.loaded:
        _loading?.complete();
        _loading = null;
      case TvFrom.error:
        final c = _loading;
        if (c != null && !c.isCompleted) c.completeError(KaraokeException((m['message'] as String?) ?? 'The TV could not play that.'));
        _loading = null;
    }
  }

  void _gone() {
    final c = _loading;
    if (c != null && !c.isCompleted) c.completeError(const KaraokeException('The TV went away.'));
    _loading = null;
  }

  /// The TV has its own sounds.
  @override
  Future<void> prepare(SoundfontChoice choice) async {
    if (isLost) throw const KaraokeException('The TV went away.');
  }

  @override
  Future<void> load(Uint8List midi) async {
    if (isLost) throw const KaraokeException('The TV went away.');
    final wait = Completer<void>();
    _loading = wait;
    _state = const KaraokeState();
    _midi = midi;
    _wantPlaying = false;
    link.send(TvTo.load, {'bytes': base64.encode(midi)});
    await wait.future.timeout(const Duration(seconds: 30), onTimeout: () => throw const KaraokeException('The TV did not answer.'));
  }

  @override
  Future<void> play() async {
    _wantPlaying = true;
    link.send(TvTo.play);
  }

  @override
  Future<void> pause() async {
    _wantPlaying = false;
    link.send(TvTo.pause);
  }

  @override
  Future<void> stop() async {
    _wantPlaying = false;
    link.send(TvTo.stop);
  }

  @override
  Future<void> seek(int tick) async {
    _state = KaraokeState(playing: _state.playing, done: false, tick: tick, totalTicks: _state.totalTicks);
    link.send(TvTo.seek, {'tick': tick});
  }

  @override
  Future<void> setTempo(double factor) async => link.send(TvTo.tempo, {'v': _tempo = factor});

  /// Tells the TV the key the song is in (it is shown there).
  void tellKey(int semitones) => link.send(TvTo.info, {'key': _key = semitones});

  @override
  Future<void> setGain(double gain) async => link.send(TvTo.gain, {'v': _gain = gain});

  @override
  Future<KaraokeState> state() async => _state;

  @override
  Future<void> release() async {
    await _sub.cancel();
    await _again.cancel();
    await link.release();
    await _asks.close();
  }
}
