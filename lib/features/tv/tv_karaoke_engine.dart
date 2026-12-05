/// The phone side: a [KaraokeEngine] whose sound is made by a TV. The karaoke player does not know the difference; it asks to play,
/// seek, change the speed, and reads where the TV says the song is. See docs/26_TV_MODE.md.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:web_socket_channel/web_socket_channel.dart';

import '../karaoke/karaoke_engine.dart';
import '../karaoke/soundfont_store.dart';
import 'tv_protocol.dart';

/// A TV that said yes (or no) to a phone.
class TvWelcome {
  const TvWelcome({required this.token, required this.tv});

  /// Given back instead of the four digits the next time.
  final String token;
  final String tv;
}

class TvKaraokeEngine implements KaraokeEngine {
  TvKaraokeEngine._(this._channel, this.tv, this.token, this._sub);

  final WebSocketChannel _channel;
  final String tv;

  /// For the next time (the four digits are not asked again).
  final String token;
  final StreamSubscription<dynamic> _sub;
  KaraokeState _state = const KaraokeState();
  Completer<void>? _loading;
  final _lost = Completer<void>();
  final _asks = StreamController<String>.broadcast();

  /// What the person pressed on the TV's remote that the phone must do (`TvFrom.ask`: next, previous, tempoUp, tempoDown, keyUp, keyDown).
  Stream<String> get asks => _asks.stream;

  /// Completes when the TV is gone (turned off, the Wi-Fi went, or the person on the TV went back).
  Future<void> get lost => _lost.future;
  bool get isLost => _lost.isCompleted;

  /// Connects to the TV at [host]:[port] and says who this phone is; with the [pin] shown on the TV, or the [token] it gave before.
  /// Throws a [KaraokeException] with a plain reason.
  static Future<TvKaraokeEngine> connect(
    String host,
    int port, {
    required String phoneName,
    String? pin,
    String? token,
    WebSocketChannel Function(Uri)? open,
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final channel = (open ?? WebSocketChannel.connect)(Uri.parse('ws://$host:$port'));
    try {
      await channel.ready.timeout(timeout);
    } catch (_) {
      throw const KaraokeException('Could not reach the TV. Is it on the same Wi-Fi, with RemoteTunes open on it?');
    }
    channel.sink.add(tvEncode(TvTo.hello, {'name': phoneName, if (pin != null) 'pin': pin, if (token != null) 'token': token}));
    // The one listener of the link: the first message is the answer to the hello, the rest go to the engine.
    final answer = Completer<Map<String, Object?>>();
    TvKaraokeEngine? engine;
    final sub = channel.stream.listen(
      (frame) {
        final m = tvDecode(frame);
        if (m == null) return;
        if (!answer.isCompleted) {
          answer.complete(m);
        } else {
          engine?._hear(m);
        }
      },
      onDone: () {
        if (!answer.isCompleted) answer.complete({'t': TvFrom.denied, 'why': 'The TV did not answer.'});
        engine?._gone();
      },
      onError: (_) {
        if (!answer.isCompleted) answer.complete({'t': TvFrom.denied, 'why': 'The TV did not answer.'});
        engine?._gone();
      },
    );
    final reply = await answer.future.timeout(timeout, onTimeout: () => {'t': TvFrom.denied, 'why': 'The TV did not answer.'});
    if (reply['t'] != TvFrom.welcome) {
      await sub.cancel();
      await channel.sink.close();
      throw KaraokeException((reply['why'] as String?) ?? 'The TV said no.');
    }
    return engine = TvKaraokeEngine._(channel, (reply['tv'] as String?) ?? host, (reply['token'] as String?) ?? '', sub);
  }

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
    if (!_lost.isCompleted) _lost.complete();
    final c = _loading;
    if (c != null && !c.isCompleted) c.completeError(const KaraokeException('The TV went away.'));
    _loading = null;
  }

  void _send(String kind, [Map<String, Object?> data = const {}]) {
    if (isLost) return;
    try {
      _channel.sink.add(tvEncode(kind, data));
    } catch (_) {}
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
    _send(TvTo.load, {'bytes': base64.encode(midi)});
    await wait.future.timeout(const Duration(seconds: 30), onTimeout: () => throw const KaraokeException('The TV did not answer.'));
  }

  @override
  Future<void> play() async => _send(TvTo.play);

  @override
  Future<void> pause() async => _send(TvTo.pause);

  @override
  Future<void> stop() async => _send(TvTo.stop);

  @override
  Future<void> seek(int tick) async {
    _state = KaraokeState(playing: _state.playing, done: false, tick: tick, totalTicks: _state.totalTicks);
    _send(TvTo.seek, {'tick': tick});
  }

  @override
  Future<void> setTempo(double factor) async => _send(TvTo.tempo, {'v': factor});

  /// Tells the TV the key the song is in (it is shown there).
  void tellKey(int semitones) => _send(TvTo.info, {'key': semitones});

  @override
  Future<void> setGain(double gain) async => _send(TvTo.gain, {'v': gain});

  @override
  Future<KaraokeState> state() async => _state;

  @override
  Future<void> release() async {
    _send(TvTo.bye);
    await _sub.cancel();
    try {
      await _channel.sink.close();
    } catch (_) {}
    if (!_lost.isCompleted) _lost.complete();
    await _asks.close();
  }
}
