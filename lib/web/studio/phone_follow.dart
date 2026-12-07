/// "In-sync with the phone": this browser is the phone's speaker and one more remote for it. The phone stays
/// the player (one queue, one position, whichever side the buttons are pressed on); two lines run to it,
/// one to control it as a second phone does, one on which it says what to sound.
library;

import 'dart:async';

import 'package:web_socket_channel/web_socket_channel.dart';

import '../../core/models/enums.dart';
import '../../core/protocol/protocol.dart';
import '../../core/transport/remote_transport.dart';
import '../../features/controller/controller_client.dart';
import '../../features/tv/tv_protocol.dart';
import 'browser_audio.dart';
import 'phone_api.dart';

typedef SocketOpener = WebSocketChannel Function(Uri uri);

class FollowPhone {
  FollowPhone({required PhoneApi api, required BrowserAudio audio, SocketOpener socket = WebSocketChannel.connect, Duration retry = const Duration(seconds: 3), this.sound = true, void Function()? onTakenBack})
      : client = ControllerClient(
          transportFactory: (_, __) => SocketTransport(() => socket(api.socket('control'))),
          // A hidden tab may only get to run once a minute; a line that closes is noticed at once anyway.
          connectionTimeout: const Duration(minutes: 3),
        ),
        speaker = PhoneSpeaker(open: () => socket(api.socket('speaker')), audio: audio, fileUrl: (path) => '${api.base}/$path', retry: retry, onTakenBack: onTakenBack);

  /// False: this page is only the remote, and the music stays on the phone.
  final bool sound;
  final ControllerClient client;
  final PhoneSpeaker speaker;

  Future<void> start() async {
    if (sound) speaker.start();
    // (The address is in the transport itself: these only say "the local way".)
    await client.connect(host: 'phone', port: 1, deviceName: 'Computer', mode: ConnectionMode.localOnly);
  }

  /// The sound goes back to the phone, which plays on (leaving any other way pauses it).
  Future<void> handBack() => speaker.handBack();

  Future<void> dispose() async {
    await speaker.stop();
    await client.disconnect();
    await client.dispose();
  }
}

/// The control line, over the browser's own web socket.
class SocketTransport implements RemoteTransport {
  SocketTransport(this._open);

  final WebSocketChannel Function() _open;
  WebSocketChannel? _channel;
  final _messages = StreamController<RemoteMessage>();

  @override
  Stream<RemoteMessage> get messages => _messages.stream;

  void _close() {
    if (!_messages.isClosed) _messages.close();
  }

  @override
  Future<void> connect() async {
    try {
      final channel = _open();
      await channel.ready;
      _channel = channel;
      channel.stream.listen(
        (raw) {
          try {
            _messages.add(RemoteMessage.decode(raw));
          } on ProtocolException {
            // Not a message: ignored.
          }
        },
        onDone: _close,
        onError: (_) => _close(),
        cancelOnError: true,
      );
    } catch (_) {
      throw TransportException(PhoneApi.unreachable);
    }
  }

  @override
  Future<void> send(RemoteMessage message) async {
    final channel = _channel;
    if (channel == null) throw TransportException('Not connected.');
    channel.sink.add(message.encode());
  }

  @override
  Future<void> disconnect({bool intentional = true}) async {
    final channel = _channel;
    _channel = null;
    try {
      await channel?.sink.close(intentional ? CloseCodes.controllerDisconnected : CloseCodes.connectionLost);
    } catch (_) {}
    _close();
  }
}

/// Sounds what the phone says: this song, from here, playing or not, this loud.
class PhoneSpeaker {
  PhoneSpeaker({required this.open, required this.audio, required this.fileUrl, this.retry = const Duration(seconds: 3), this.onTakenBack});

  /// The phone took its music back: this computer is not its speaker any more.
  final void Function()? onTakenBack;

  final WebSocketChannel Function() open;
  final BrowserAudio audio;

  /// The full address of one of the phone's files (`audio/12`).
  final String Function(String path) fileUrl;
  final Duration retry;

  /// How far apart this computer and the phone may drift before the song is moved.
  static const slack = 1500;

  bool _on = false;
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _frames;
  StreamSubscription<Duration>? _positions;
  Timer? _again;

  /// One thing at a time, in the order the phone said them.
  Future<void> _work = Future<void>.value();

  bool _loaded = false;
  bool _playing = false;
  int _positionMs = 0;
  double? _volume;
  double? _speed;

  void start() {
    if (_on) return;
    _on = true;
    _positions = audio.position.listen((p) => _positionMs = p.inMilliseconds);
    unawaited(_connect());
  }

  Future<void> _connect() async {
    try {
      final channel = open();
      await channel.ready;
      if (!_on) {
        unawaited(channel.sink.close());
        return;
      }
      _channel = channel;
      _frames = channel.stream.listen(
        (frame) {
          final m = tvDecode(frame);
          // Heard at once: the line closes right after, and must not be opened again.
          if (m != null && m['t'] == TvTo.castStop && m['takenBack'] == true && _on) {
            _on = false;
            _again?.cancel();
            _loaded = false;
            _playing = false;
            unawaited(audio.pause());
            onTakenBack?.call();
            return;
          }
          if (m != null) _work = _work.then((_) => _handle(m)).catchError((Object _) {});
        },
        onDone: _lost,
        onError: (_) => _lost(),
        cancelOnError: true,
      );
    } catch (_) {
      _lost();
    }
  }

  void _lost() {
    if (!_on && !_released.isCompleted) _released.complete();
    _channel = null;
    _loaded = false;
    _playing = false;
    unawaited(audio.pause());
    if (!_on) return;
    _again?.cancel();
    _again = Timer(retry, () => unawaited(_connect()));
  }

  Future<void> _handle(Map<String, Object?> m) async {
    if (!_on) return;
    final ms = (m['positionMs'] as num?)?.toInt() ?? 0;
    final playing = m['playing'] == true;
    switch (m['t']) {
      case TvTo.cast:
        final url = m['url'] is String ? m['url'] as String : fileUrl('${m['path']}');
        final loading = Stopwatch()..start();
        _loaded = false;
        await audio.setSource(url);
        await _settings(m);
        // The phone went on while the song was being fetched.
        await _seek(ms + (playing ? loading.elapsedMilliseconds : 0));
        _loaded = true;
        _playing = playing;
        playing ? await audio.play() : await audio.pause();
      case TvTo.castState:
        await _settings(m);
        if (!_loaded) return;
        if ((ms - _positionMs).abs() > slack) {
          await _seek(ms);
          if (playing) await audio.play();
        }
        if (playing != _playing) {
          _playing = playing;
          playing ? await audio.play() : await audio.pause();
        }
      case TvTo.castStop:
        _loaded = false;
        _playing = false;
        await audio.pause();
    }
  }

  Future<void> _settings(Map<String, Object?> m) async {
    final volume = (m['volume'] as num?)?.toDouble();
    if (volume != null && volume != _volume) await audio.setVolume(_volume = volume);
    final speed = (m['speed'] as num?)?.toDouble();
    if (speed != null && speed != _speed) await audio.setSpeed(_speed = speed);
  }

  Future<void> _seek(int ms) async {
    _positionMs = ms;
    await audio.seek(Duration(milliseconds: ms));
  }

  final _released = Completer<void>();

  /// Asks the phone to take the music back, and waits (a little) for it to let this speaker go.
  Future<void> handBack() async {
    final channel = _channel;
    if (channel == null) return;
    _on = false; // not to be taken up again
    _again?.cancel();
    channel.sink.add(tvEncode(TvFrom.ask, {'what': 'handBack'}));
    await _released.future.timeout(const Duration(seconds: 2), onTimeout: () {});
  }

  Future<void> stop() async {
    _on = false;
    _again?.cancel();
    await _frames?.cancel();
    await _positions?.cancel();
    try {
      await _channel?.sink.close();
    } catch (_) {}
    _channel = null;
    await audio.dispose();
  }
}
