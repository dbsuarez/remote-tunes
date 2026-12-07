/// The phone's connection to a TV: says hello (with the four digits or the token), then carries the messages both ways. The karaoke
/// engine and the music cast both sit on it. See docs/26_TV_MODE.md.
library;

import 'dart:async';

import 'package:web_socket_channel/web_socket_channel.dart';

import '../../core/keep_alive.dart';
import '../karaoke/karaoke_engine.dart' show KaraokeException;
import 'cast_ports.dart';
import 'tv_protocol.dart';

class TvLink implements CastLink {
  TvLink._(this._channel, this.tv, this.token, this._sub) {
    // With the screen locked the phone would stop the app and the TV would lose it: keep it running for as long as the link
    // lives.
    unawaited(keepAlive.hold(_holder, 'Connected to $tv'));
  }

  /// What keeps the app running while it is linked to a TV (replaced in tests).
  static KeepAlive keepAlive = const KeepAlive();

  late final String _holder = 'tv-${identityHashCode(this)}';

  final WebSocketChannel _channel;
  final StreamSubscription<dynamic> _sub;

  /// The name of the TV.
  @override
  final String tv;

  /// For the next time (the four digits are not asked again).
  final String token;

  final _messages = StreamController<Map<String, Object?>>.broadcast();
  final _lost = Completer<void>();

  /// What the TV says (everything after its welcome).
  @override
  Stream<Map<String, Object?>> get messages => _messages.stream;

  /// Completes when the TV is gone (turned off, the Wi-Fi went, or the person on the TV went back).
  @override
  Future<void> get lost => _lost.future;
  @override
  bool get isLost => _lost.isCompleted;

  /// Connects to the TV at [host]:[port] and says who this phone is; with the [pin] shown on the TV, or the [token] it gave before.
  /// Throws a [KaraokeException] with a plain reason.
  static Future<TvLink> connect(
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
    // The one listener of the link: the first message is the answer to the hello, the rest go on to whoever listens.
    final answer = Completer<Map<String, Object?>>();
    TvLink? link;
    final sub = channel.stream.listen(
      (frame) {
        final m = tvDecode(frame);
        if (m == null) return;
        if (!answer.isCompleted) {
          answer.complete(m);
        } else {
          link?._messages.add(m);
        }
      },
      onDone: () {
        if (!answer.isCompleted) answer.complete({'t': TvFrom.denied, 'why': 'The TV did not answer.'});
        link?._gone();
      },
      onError: (_) {
        if (!answer.isCompleted) answer.complete({'t': TvFrom.denied, 'why': 'The TV did not answer.'});
        link?._gone();
      },
    );
    final reply = await answer.future.timeout(timeout, onTimeout: () => {'t': TvFrom.denied, 'why': 'The TV did not answer.'});
    if (reply['t'] != TvFrom.welcome) {
      await sub.cancel();
      await channel.sink.close();
      throw KaraokeException((reply['why'] as String?) ?? 'The TV said no.');
    }
    return link = TvLink._(channel, (reply['tv'] as String?) ?? host, (reply['token'] as String?) ?? '', sub);
  }

  void _gone() {
    if (_lost.isCompleted) return;
    _lost.complete();
    unawaited(keepAlive.release(_holder));
  }

  @override
  void send(String kind, [Map<String, Object?> data = const {}]) {
    if (isLost) return;
    try {
      _channel.sink.add(tvEncode(kind, data));
    } catch (_) {}
  }

  /// Says goodbye and lets go.
  @override
  Future<void> release() async {
    send(TvTo.bye);
    await _sub.cancel();
    try {
      await _channel.sink.close();
    } catch (_) {}
    _gone();
    await _messages.close();
  }
}
