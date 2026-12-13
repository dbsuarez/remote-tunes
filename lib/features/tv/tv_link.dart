/// The phone's connection to a TV: says hello (with the four digits or the token), then carries the messages both ways. The karaoke
/// engine and the music cast both sit on it. See docs/26_TV_MODE.md.
library;

import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleState, WidgetsBinding;
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../core/keep_alive.dart';
import '../karaoke/karaoke_engine.dart' show KaraokeException;
import 'cast_ports.dart';
import 'tv_log.dart';
import 'tv_protocol.dart';

class TvLink implements CastLink {
  TvLink._(this._dial, this._channel, this.tv, this.token, this._holds, this.retryEvery, this.giveUpAfter, this.giveUpAway) {
    // With the screen locked the phone would stop the app and the TV would lose it: keep it running for as long as the link
    // lives.
    unawaited(keepAlive.hold(_holder, 'Connected to $tv'));
    open.add(this);
    TvLog.instance.add('connected to the TV "$tv"', sticky: true);
    var seen = DateTime.now();
    _awake = Timer.periodic(const Duration(seconds: 5), (_) {
      final now = DateTime.now();
      final slept = now.difference(seen).inSeconds;
      seen = now;
      if (slept > 20) TvLog.instance.add('this phone stopped the app for $slept seconds');
    });
  }

  /// Notices, for the log, that Android stopped the app for a while.
  Timer? _awake;

  /// Someone is looking at the app (replaced in tests).
  static bool Function() inView = _inView;

  static bool _inView() {
    try {
      final s = WidgetsBinding.instance.lifecycleState;
      return s == null || s == AppLifecycleState.resumed || s == AppLifecycleState.inactive;
    } catch (_) {
      return true;
    }
  }

  /// The TVs this phone is linked to now.
  static final open = <TvLink>{};

  /// Keeps the log a TV sent and says what to tell the person there (replaced by the app and in tests).
  static Future<({bool ok, String message})> Function(Map<String, Object?> log)? onLog;

  Completer<Map<String, Object?>>? _wantLog;

  /// The log of the TV, or null when it does not answer (an older version does not).
  Future<Map<String, Object?>?> askLog({Duration wait = const Duration(seconds: 6)}) async {
    if (isLost || _down) return null;
    final c = _wantLog ??= Completer<Map<String, Object?>>();
    send(TvTo.logAsk);
    try {
      return await c.future.timeout(wait);
    } on TimeoutException {
      return null;
    } finally {
      if (identical(_wantLog, c)) _wantLog = null;
    }
  }

  /// The TV sent its log: for whoever asked, or (the button on the TV) to be kept.
  Future<void> _logCame(Map<String, Object?> m) async {
    final c = _wantLog;
    if (m['asked'] == true) {
      if (c != null && !c.isCompleted) c.complete(m);
      return;
    }
    ({bool ok, String message}) said;
    try {
      said = await onLog?.call(m) ?? (ok: false, message: 'This phone cannot keep the log.');
    } catch (e) {
      logProblem('keeping the TV log', e);
      said = (ok: false, message: 'The phone could not keep the log.');
    }
    send(TvTo.logSaved, {'ok': said.ok, 'message': said.message});
  }

  /// What keeps the app running while it is linked to a TV (replaced in tests).
  static KeepAlive keepAlive = const KeepAlive();

  late final String _holder = 'tv-${identityHashCode(this)}';

  /// Opens a line to the same TV again.
  final Future<_Line> Function({String? pin, String? token}) _dial;
  _Line _channel;

  /// This TV waits for a phone whose line broke, and says goodbye when it means to end it.
  bool _holds;

  /// How often a broken line is tried again, and for how long: while someone is looking at the app, and with the phone locked (its
  /// Wi-Fi may sleep for minutes, and nobody is waiting for the sound to come back here).
  final Duration retryEvery;
  final Duration giveUpAfter;
  final Duration giveUpAway;

  /// The name of the TV.
  @override
  final String tv;

  /// For the next time (the four digits are not asked again).
  final String token;

  final _messages = StreamController<Map<String, Object?>>.broadcast();
  final _back = StreamController<bool>.broadcast();
  final _lost = Completer<void>();
  bool _down = false;
  bool _released = false;

  /// Something that changes what the TV holds could not be said while the line was broken.
  bool _missed = false;

  /// Counts what changes what the TV holds. The TV says the last one it heard when the line is back: what was sent into a dead line
  /// is noticed that way.
  int _serial = 0;
  static const _changes = {TvTo.cast, TvTo.castStop, TvTo.load, TvTo.stop};

  /// What the TV says (everything after its welcome).
  @override
  Stream<Map<String, Object?>> get messages => _messages.stream;

  /// The line broke and is there again: true when the TV must be sent the song again.
  @override
  Stream<bool> get back => _back.stream;

  /// Completes when the TV is gone for good (turned off, or the person on the TV went back, or it could not be reached again).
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
    Duration retryEvery = const Duration(seconds: 2),
    Duration giveUpAfter = const Duration(minutes: 2),
    Duration giveUpAway = const Duration(minutes: 5),
  }) async {
    // The pings notice a line that died without a word. Not too soon: a phone that is being locked can be silent for some seconds.
    final opener = open ?? (Uri uri) => IOWebSocketChannel.connect(uri, pingInterval: tvPingEvery);
    Future<_Line> dial({String? pin, String? token}) => _Line.open(opener, Uri.parse('ws://$host:$port'), {'name': phoneName, if (pin != null) 'pin': pin, if (token != null) 'token': token}, timeout);
    final how = token != null ? 'as a phone it knows' : pin != null ? 'with the four digits' : 'without a code';
    TvLog.instance.add('connecting to the TV at $host, $how', sticky: true);
    final started = DateTime.now();
    final _Line line;
    try {
      line = await dial(pin: pin, token: token);
    } catch (e) {
      TvLog.instance.add('could not connect to the TV at $host after ${DateTime.now().difference(started).inMilliseconds} ms: ${e is KaraokeException ? e.message : e}', sticky: true);
      rethrow;
    }
    final link = TvLink._(dial, line, (line.welcome['tv'] as String?) ?? host, (line.welcome['token'] as String?) ?? '', line.welcome['holds'] == true, retryEvery, giveUpAfter, giveUpAway);
    // (An older TV does not say.)
    TvLog.instance.add('the TV runs ${line.welcome['version'] ?? 'an older version (before 1.0.124)'}', sticky: true);
    link._listen(line);
    return link;
  }

  /// The line is broken just now, and is tried again.
  bool get isDown => _down;

  /// This TV can say a text and play a sound of the phone.
  bool get makesSounds => _channel.welcome['sounds'] == true;

  void _listen(_Line line) {
    line.listen(
      (m) {
        if (_released || !identical(line, _channel)) return;
        if (m['t'] == TvFrom.log) {
          unawaited(_logCame(m));
          return;
        }
        TvLog.instance.message(m, out: false);
        if (m['t'] == TvFrom.bye) {
          _gone();
          return;
        }
        _messages.add(m);
      },
      () {
        if (_released || isLost || _down || !identical(line, _channel)) return;
        // A TV that does not wait has dropped this phone: there is nothing to go back to.
        if (!_holds) {
          _gone();
          return;
        }
        _down = true;
        TvLog.instance.add('the line to the TV broke; trying again');
        unawaited(_again());
      },
    );
  }

  Future<void> _again() async {
    // The time spent trying. A try counts for ten seconds at most: while Android stops the app no time is spent trying.
    var looked = Duration.zero, tried = Duration.zero;
    var at = DateTime.now();
    while (!_released && !isLost && looked < giveUpAfter && tried < giveUpAway) {
      final now = DateTime.now();
      var spent = now.difference(at);
      at = now;
      if (spent.isNegative) spent = Duration.zero;
      if (spent > const Duration(seconds: 10)) spent = const Duration(seconds: 10);
      tried += spent;
      if (inView()) looked += spent;
      await Future<void>.delayed(retryEvery);
      if (_released || isLost) return;
      final _Line line;
      try {
        line = await _dial(token: token);
      } on KaraokeException {
        continue;
      }
      if (_released || isLost) {
        await line.close();
        return;
      }
      unawaited(_channel.close());
      _channel = line;
      _holds = line.welcome['holds'] == true;
      _down = false;
      final heard = line.welcome['heard'];
      final again = line.welcome['kept'] != true || _missed || (heard is num && heard != _serial);
      _missed = false;
      _listen(line);
      TvLog.instance.add('the line to the TV is back');
      _back.add(again);
      return;
    }
    _gone();
  }

  void _gone() {
    if (_lost.isCompleted) return;
    _awake?.cancel();
    open.remove(this);
    TvLog.instance.add('the link to the TV ended', sticky: true);
    _lost.complete();
    unawaited(keepAlive.release(_holder));
  }

  @override
  void send(String kind, [Map<String, Object?> data = const {}]) {
    if (isLost) return;
    if (_down) {
      if (_changes.contains(kind)) _missed = true;
      return;
    }
    TvLog.instance.message({'t': kind, ...data}, out: true);
    _channel.send(tvEncode(kind, _changes.contains(kind) ? {...data, 'serial': ++_serial} : data));
  }

  /// Says goodbye and lets go.
  @override
  Future<void> release() async {
    send(TvTo.bye);
    _released = true;
    await _channel.close();
    _gone();
    await _messages.close();
    await _back.close();
  }
}

/// One socket to the TV, let in: what it said first, and then the rest.
class _Line {
  _Line._(this._channel);

  final WebSocketChannel _channel;
  late final StreamSubscription<dynamic> _sub;
  late final Map<String, Object?> welcome;
  void Function(Map<String, Object?>)? _heard;
  void Function()? _closed;
  final _early = <Map<String, Object?>>[];
  bool _done = false;

  static Future<_Line> open(WebSocketChannel Function(Uri) opener, Uri uri, Map<String, Object?> hello, Duration timeout) async {
    const unreachable = KaraokeException('Could not reach the TV. Is it on the same Wi-Fi, with RemoteTunes open on it?');
    final WebSocketChannel channel;
    try {
      channel = opener(uri);
      await channel.ready.timeout(timeout);
    } catch (e) {
      // The reason itself, for Send log (the person is told the plain words).
      TvLog.instance.add('the TV could not be reached: ${e is TimeoutException ? 'no answer in ${timeout.inSeconds} s' : e}', sticky: true);
      throw unreachable;
    }
    final line = _Line._(channel);
    // The one listener of the socket: the first message is the answer to the hello, the rest go on to whoever listens.
    final answer = Completer<Map<String, Object?>>();
    void end() {
      if (!answer.isCompleted) answer.complete({'t': TvFrom.denied, 'why': 'The TV did not answer.'});
      line._done = true;
      line._closed?.call();
    }

    line._sub = channel.stream.listen(
      (frame) {
        final m = tvDecode(frame);
        if (m == null) return;
        if (!answer.isCompleted) {
          answer.complete(m);
        } else if (line._heard case final heard?) {
          heard(m);
        } else {
          line._early.add(m);
        }
      },
      onDone: end,
      onError: (_) => end(),
    );
    channel.sink.add(tvEncode(TvTo.hello, hello));
    final reply = await answer.future.timeout(timeout, onTimeout: () => {'t': TvFrom.denied, 'why': 'The TV did not answer.'});
    if (reply['t'] != TvFrom.welcome) {
      await line.close();
      throw KaraokeException((reply['why'] as String?) ?? 'The TV said no.');
    }
    line.welcome = reply;
    return line;
  }

  void listen(void Function(Map<String, Object?>) heard, void Function() closed) {
    _heard = heard;
    _closed = closed;
    for (final m in _early) {
      heard(m);
    }
    _early.clear();
    if (_done) closed();
  }

  void send(String frame) {
    try {
      _channel.sink.add(frame);
    } catch (_) {}
  }

  Future<void> close() async {
    _heard = null;
    _closed = null;
    await _sub.cancel();
    try {
      // A dead line may never finish closing.
      await _channel.sink.close().timeout(const Duration(seconds: 2));
    } catch (_) {}
  }
}
