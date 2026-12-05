/// The TV side: waits for a phone, plays the song the phone sends through the TV's own synthesizer and tells the phone where it
/// is. The screen reads [TvDisplay]. See docs/26_TV_MODE.md.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../karaoke/karaoke_engine.dart';
import '../karaoke/midi_file.dart';
import '../karaoke/soundfont_store.dart';
import 'tv_protocol.dart';

/// What the TV screen shows: nothing yet (the waiting page), or the song that the phone sent.
class TvDisplay extends ChangeNotifier {
  /// The phone that is connected, or null.
  String? phone;
  MidiFile? file;
  bool playing = false;
  bool done = false;
  int tick = 0;
  String? error;

  /// What the phone has set (the speed, and the key in semitones), to show on the TV.
  double tempo = 1;
  int key = 0;

  /// Where the song is, in milliseconds of the song (the words are timed in these).
  final position = ValueNotifier<int>(0);

  void changed() => notifyListeners();

  @override
  void dispose() {
    position.dispose();
    super.dispose();
  }
}

class TvDisplayServer {
  TvDisplayServer({
    required this.engine,
    required this.store,
    required this.name,
    this.advertise,
    this.tokens,
    this.onTokens,
    String Function()? newPin,
    this.pollEvery = const Duration(milliseconds: 100),
  })  : _newPin = newPin ?? _randomPin,
        pin = (newPin ?? _randomPin)();

  final KaraokeEngine engine;
  final SoundfontStore store;

  /// What the phone shows for this TV.
  final String name;

  /// Tells the network the TV is here (mDNS); a test passes nothing.
  final Future<void> Function(String name, int port)? advertise;

  /// The phones that have been let in before (by the token they were given); kept by the caller between runs.
  final Set<String>? tokens;

  /// Told when a phone was let in for the first time, to keep the tokens for the next run.
  final void Function(Set<String> tokens)? onTokens;
  final String Function() _newPin;
  final Duration pollEvery;

  /// The four digits the phone is asked for the first time.
  String pin;
  final display = TvDisplay();

  HttpServer? _http;
  WebSocketChannel? _phone;
  Timer? _timer;
  bool _busy = false;
  int _wrong = 0;
  late final Set<String> _tokens = tokens ?? <String>{};

  static String _randomPin() => math.Random.secure().nextInt(10000).toString().padLeft(4, '0');

  int get port => _http?.port ?? 0;

  Future<int> start({int port = tvPort}) async {
    final handler = webSocketHandler((WebSocketChannel channel, String? _) => _connected(channel));
    try {
      _http = await shelf_io.serve(handler, InternetAddress.anyIPv4, port);
    } on SocketException {
      _http = await shelf_io.serve(handler, InternetAddress.anyIPv4, 0);
    }
    await advertise?.call(name, _http!.port);
    return _http!.port;
  }

  void _connected(WebSocketChannel channel) {
    var allowed = false;
    channel.stream.listen(
      (frame) async {
        final m = tvDecode(frame);
        if (m == null) return;
        if (!allowed) {
          final token = m['token'];
          final entered = m['pin'];
          if (m['t'] != TvTo.hello) return;
          String? give;
          if (token is String && _tokens.contains(token)) {
            give = token;
          } else if (entered is String && entered == pin) {
            give = base64Url.encode(List<int>.generate(18, (_) => math.Random.secure().nextInt(256)));
            _tokens.add(give);
            onTokens?.call(_tokens);
          } else {
            // Too many wrong codes: another code is made, so it cannot be guessed by trying.
            if (++_wrong >= 5) {
              pin = _newPin();
              _wrong = 0;
              display.changed();
            }
            channel.sink.add(tvEncode(TvFrom.denied, {'why': 'That is not the code on the TV.'}));
            await channel.sink.close();
            return;
          }
          allowed = true;
          _wrong = 0;
          await _replacePhone(channel, (m['name'] as String?) ?? 'A phone');
          channel.sink.add(tvEncode(TvFrom.welcome, {'token': give, 'tv': name}));
          return;
        }
        if (!identical(_phone, channel)) return;
        await _command(m);
      },
      onDone: () {
        if (identical(_phone, channel)) unawaited(_leave());
      },
      onError: (_) {},
    );
  }

  Future<void> _replacePhone(WebSocketChannel channel, String phoneName) async {
    final old = _phone;
    _phone = channel;
    if (old != null) {
      try {
        await old.sink.close();
      } catch (_) {}
    }
    display
      ..phone = phoneName
      ..error = null;
    display.changed();
    _timer ??= Timer.periodic(pollEvery, (_) => _poll());
  }

  /// The phone has gone: the sound stops and the waiting page comes back.
  Future<void> _leave() async {
    _phone = null;
    try {
      await engine.stop();
    } catch (_) {}
    display
      ..phone = null
      ..file = null
      ..playing = false
      ..done = false
      ..tick = 0
      ..tempo = 1
      ..key = 0;
    display.position.value = 0;
    display.changed();
  }

  /// The person on the TV goes back to the waiting page (the phone is told by the link closing).
  Future<void> disconnect() async {
    final p = _phone;
    await _leave();
    try {
      await p?.sink.close();
    } catch (_) {}
  }

  void _send(String frame) {
    try {
      _phone?.sink.add(frame);
    } catch (_) {}
  }

  Future<void> _command(Map<String, Object?> m) async {
    try {
      switch (m['t']) {
        case TvTo.load:
          final bytes = Uint8List.fromList(base64.decode(m['bytes'] as String));
          final file = MidiFile.parse(bytes, fallbackTitle: (m['title'] as String?) ?? '');
          await engine.prepare(await store.choice());
          await engine.load(bytes);
          display
            ..file = file
            ..playing = false
            ..done = false
            ..tick = 0
            ..error = null;
          display.position.value = 0;
          display.changed();
          _send(tvEncode(TvFrom.loaded));
        case TvTo.play:
          await engine.play();
        case TvTo.pause:
          await engine.pause();
        case TvTo.stop:
          await engine.stop();
        case TvTo.seek:
          await engine.seek((m['tick'] as num).toInt());
        case TvTo.tempo:
          display.tempo = (m['v'] as num).toDouble();
          display.changed();
          await engine.setTempo(display.tempo);
        case TvTo.info:
          display.key = (m['key'] as num?)?.toInt() ?? 0;
          display.changed();
        case TvTo.gain:
          await engine.setGain((m['v'] as num).toDouble());
        case TvTo.bye:
          await disconnect();
      }
    } on KaraokeException catch (e) {
      _report(e.message);
    } on MidiFormatException catch (e) {
      _report(e.message);
    } catch (e) {
      _report('The TV could not do that ($e).');
    }
  }

  void _report(String message) {
    display.error = message;
    display.changed();
    _send(tvEncode(TvFrom.error, {'message': message}));
  }

  Future<void> _poll() async {
    final file = display.file;
    if (_busy || file == null || _phone == null) return;
    _busy = true;
    try {
      final s = await engine.state();
      final tick = s.done ? file.totalTicks : s.tick;
      final moved = tick != display.tick || s.playing != display.playing || s.done != display.done;
      display
        ..tick = tick
        ..playing = s.playing
        ..done = s.done;
      display.position.value = (file.secondsAt(tick) * 1000).round();
      if (moved) display.changed();
      _send(tvEncode(TvFrom.state, {'playing': s.playing, 'done': s.done, 'tick': tick, 'total': file.totalTicks}));
    } catch (_) {
      // The player is going away.
    } finally {
      _busy = false;
    }
  }

  /// Play or pause, from the TV's remote (the phone reads it back in the next state).
  Future<void> togglePlay() async {
    if (display.file == null) return;
    try {
      if (display.playing) {
        await engine.pause();
      } else {
        if (display.done) await engine.stop();
        await engine.play();
      }
    } catch (_) {}
  }

  /// Moves the song [seconds] (negative: back), from the TV's remote.
  Future<void> skip(double seconds) async {
    final file = display.file;
    if (file == null) return;
    try {
      await engine.seek(file.tickAt(file.secondsAt(display.tick) + seconds));
    } catch (_) {}
  }

  /// Asks the phone to do something only it keeps (the next song, the speed, the key): see `TvFrom.ask`.
  void ask(String what) => _send(tvEncode(TvFrom.ask, {'what': what}));

  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    await disconnect();
    await _http?.close(force: true);
    _http = null;
    display.dispose();
  }
}
