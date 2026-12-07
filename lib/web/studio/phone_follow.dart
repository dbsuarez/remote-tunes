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

  // What the phone last said of its own song, to go back to.
  Map<String, Object?>? _song;
  int _phoneMs = 0;
  bool _phonePlaying = false;

  // The song that follows, and when this one fades into it.
  String? _next;
  int? _fadeAtMs;
  int _fadeOverMs = 0;

  /// The song this computer faded into before the phone said so (the phone says only when its own fade is over).
  String? _ahead;
  Timer? _aheadWait;
  bool _noAhead = false;

  void start() {
    if (_on) return;
    _on = true;
    _positions = audio.position.listen((p) {
      _positionMs = p.inMilliseconds;
      _fadeAhead();
    });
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
            _forgetAhead();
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
    _forgetAhead();
    unawaited(audio.pause());
    if (!_on) return;
    _again?.cancel();
    _again = Timer(retry, () => unawaited(_connect()));
  }

  String _urlOf(Map<String, Object?> m) => m['url'] is String ? m['url'] as String : fileUrl('${m['path']}');

  Future<void> _handle(Map<String, Object?> m) async {
    if (!_on) return;
    final ms = (m['positionMs'] as num?)?.toInt() ?? 0;
    final playing = m['playing'] == true;
    switch (m['t']) {
      case TvTo.cast:
        final url = _urlOf(m);
        final there = _ahead == url;
        _forgetAhead();
        _noAhead = false;
        _song = {...m}..remove('fadeMs');
        _phoneMs = ms;
        _phonePlaying = playing;
        _readFade(m);
        // Already faded into it: it plays on as it is.
        if (there && playing) {
          await _settings(m);
          if ((ms - _positionMs).abs() > slack) {
            await _seek(ms);
            await audio.play();
          }
          return;
        }
        await _load(m, fadeMs: (m['fadeMs'] as num?)?.toInt() ?? 0);
      case TvTo.castNext:
        _next = _urlOf(m);
      case TvTo.castState:
        await _settings(m);
        _phoneMs = ms;
        _phonePlaying = playing;
        if (_ahead != null) {
          // The phone is still on the song before. Paused, or nowhere near its end: it is not coming here.
          if (!playing || ms < (_fadeAtMs ?? 0) - 4000) {
            _readFade(m);
            await _goBack();
          }
          return;
        }
        _readFade(m);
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
        _forgetAhead();
        _loaded = false;
        _playing = false;
        await audio.pause();
    }
  }

  /// Sounds the song of [m], fading into it over [fadeMs] if something is sounding now.
  Future<void> _load(Map<String, Object?> m, {int fadeMs = 0}) async {
    final url = _urlOf(m);
    final ms = (m['positionMs'] as num?)?.toInt() ?? 0;
    final playing = m['playing'] == true;
    final loading = Stopwatch()..start();
    // The phone went on while the song was being fetched.
    int now() => ms + (playing ? loading.elapsedMilliseconds : 0);
    final fading = fadeMs > 0 && playing && _loaded && _playing;
    final blender = audio;
    _loaded = false;
    if (fading && blender is CrossfadeAudio) {
      await _settings(m);
      _positionMs = ms;
      await blender.fadeTo(url, Duration(milliseconds: fadeMs), from: () => Duration(milliseconds: now()));
      _loaded = true;
      _playing = true;
      return;
    }
    await audio.setSource(url);
    await _settings(m);
    await _seek(now());
    _loaded = true;
    _playing = playing;
    playing ? await audio.play() : await audio.pause();
  }

  void _readFade(Map<String, Object?> m) {
    _fadeAtMs = (m['fadeAtMs'] as num?)?.toInt();
    _fadeOverMs = (m['fadeOverMs'] as num?)?.toInt() ?? 0;
  }

  /// Near the end of the song, fades into the next without waiting to be told.
  void _fadeAhead() {
    final blender = audio;
    final next = _next;
    final at = _fadeAtMs;
    if (!_on || !_loaded || !_playing || _noAhead || _ahead != null || next == null || at == null || _positionMs < at || blender is! CrossfadeAudio) return;
    final over = Duration(milliseconds: _fadeOverMs);
    _ahead = next;
    _positionMs = 0;
    _aheadWait = Timer(over + const Duration(seconds: 4), () {
      _noAhead = true;
      _work = _work.then((_) => _goBack()).catchError((Object _) {});
    });
    _work = _work.then((_) => blender.fadeTo(next, over)).catchError((Object _) {});
  }

  void _forgetAhead() {
    _aheadWait?.cancel();
    _ahead = null;
  }

  /// The phone did not follow: back to its song.
  Future<void> _goBack() async {
    final song = _song;
    if (!_on || _ahead == null || song == null) return;
    _forgetAhead();
    _loaded = false;
    await _load({...song, 'positionMs': _phoneMs, 'playing': _phonePlaying});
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
    _forgetAhead();
    await _frames?.cancel();
    await _positions?.cancel();
    try {
      await _channel?.sink.close();
    } catch (_) {}
    _channel = null;
    await audio.dispose();
  }
}
