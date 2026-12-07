/// A computer's browser as the speaker of this phone: the line to it and where it gets the songs.
library;

import 'dart:async';

import 'package:web_socket_channel/web_socket_channel.dart';

import '../tv/cast_ports.dart';
import '../tv/tv_protocol.dart';

class SpeakerLink implements CastLink {
  SpeakerLink(this._channel) {
    _sub = _channel.stream.listen(
      (frame) {
        final m = tvDecode(frame);
        if (m != null) _messages.add(m);
      },
      onDone: _gone,
      onError: (_) => _gone(),
      cancelOnError: true,
    );
  }

  final WebSocketChannel _channel;
  late final StreamSubscription<dynamic> _sub;
  final _messages = StreamController<Map<String, Object?>>.broadcast();
  final _lost = Completer<void>();

  @override
  String get tv => 'a computer';

  @override
  Stream<Map<String, Object?>> get messages => _messages.stream;

  /// A browser that loses the line opens a new one, which is a new link.
  @override
  Stream<bool> get back => const Stream.empty();

  @override
  Future<void> get lost => _lost.future;

  @override
  bool get isLost => _lost.isCompleted;

  void _gone() {
    if (!_lost.isCompleted) _lost.complete();
  }

  @override
  void send(String kind, [Map<String, Object?> data = const {}]) {
    if (isLost) return;
    try {
      _channel.sink.add(tvEncode(kind, data));
    } catch (_) {}
  }

  @override
  Future<void> release() async {
    await _sub.cancel();
    _gone();
    try {
      await _channel.sink.close();
    } catch (_) {}
  }
}

/// The songs and covers are already served by the computer's web server, behind its cookie.
class ComputerSongs implements CastSource {
  const ComputerSongs();

  @override
  Future<void> start() async {}

  @override
  Future<void> stop() async {}

  @override
  Map<String, Object?> audioAt(int songId) => {'path': 'audio/$songId'};

  @override
  String artAt(int songId) => 'art/$songId';
}
