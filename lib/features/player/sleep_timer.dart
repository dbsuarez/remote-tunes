import 'dart:async';

/// The sleep timer: pauses playback after a time. One instance is shared by
/// the Player server (for Controllers) and this phone's own screens, so the
/// timer is the same whoever set it.
///
/// It can let the last song finish: when the time is up the player is asked to stop after it. Otherwise the music fades out
/// over the last [fadeFor] (when [fadeOn] says so) and its volume is given back once it has paused.
class SleepTimerService {
  SleepTimerService({required this.onFire, this.afterSong, this.cancelAfterSong, this.fade, this.fadeOn, DateTime Function()? now})
      : _now = now ?? DateTime.now;

  /// Holds the music to a share of its volume (1: all of it again).
  final Future<void> Function(double share)? fade;

  /// Whether to fade out (the setting); none when null.
  final bool Function()? fadeOn;

  static const fadeFor = Duration(seconds: 30);
  Timer? _fadeStart;
  Timer? _fading;

  /// Asks the player to pause once the song playing ends, calling [done] then. False if it cannot
  /// (nothing playing, a stream with no end): it is paused at once instead.
  final Future<bool> Function(void Function() done)? afterSong;
  final void Function()? cancelAfterSong;

  bool _finishSong = false;
  bool _waiting = false;

  /// The time is up and the last song is being played to its end.
  bool get finishingSong => _waiting;

  /// Changes with every [set], so an answer that comes late is not used.
  int _round = 0;

  final DateTime Function() _now;

  /// Called when the time is up (pauses playback).
  final Future<void> Function() onFire;

  Timer? _timer;
  DateTime? _endsAt;
  final StreamController<int> _changes = StreamController<int>.broadcast();

  /// Fires with the seconds left whenever the timer is set, cancelled or ends.
  Stream<int> get changes => _changes.stream;

  /// Seconds left (rounded up), 0 when it is off.
  int get secondsLeft {
    final end = _endsAt;
    if (end == null) return 0;
    final ms = end.difference(_now()).inMilliseconds;
    return ms <= 0 ? 0 : (ms / 1000).ceil();
  }

  bool get isRunning => _endsAt != null;

  /// Starts the timer for [d], or with null cancels it. With [finishSong] the song playing when the
  /// time is up is played to its end.
  void set(Duration? d, {bool finishSong = false}) {
    _round++;
    _finishSong = finishSong;
    _stopWaiting();
    _stopFade(giveBack: true);
    _timer?.cancel();
    _timer = null;
    _endsAt = (d == null || d <= Duration.zero) ? null : _now().add(d);
    if (_endsAt != null) {
      _timer = Timer(d!, () async {
        _endsAt = null;
        _timer = null;
        await _timeUp();
      });
      if (!finishSong && fade != null && (fadeOn?.call() ?? false)) {
        final wait = d - fadeFor;
        _fadeStart = Timer(wait.isNegative ? Duration.zero : wait, _beginFade);
      }
    }
    if (!_changes.isClosed) _changes.add(secondsLeft);
  }

  /// Steps the volume down, each second, to nothing at the end.
  void _beginFade() {
    _fadeStart = null;
    final over = _endsAt?.difference(_now()) ?? Duration.zero;
    if (over <= Duration.zero) return;
    _faded = true;
    final total = over.inMilliseconds;
    void step() {
      final left = _endsAt?.difference(_now()).inMilliseconds ?? 0;
      unawaited(fade!((left / total).clamp(0.0, 1.0)).catchError((Object _) {}));
    }

    step();
    _fading = Timer.periodic(const Duration(seconds: 1), (_) => step());
  }

  /// The volume was turned down (it is given back after the pause, or when the timer is changed).
  bool _faded = false;

  void _stopFade({required bool giveBack}) {
    _fadeStart?.cancel();
    _fadeStart = null;
    _fading?.cancel();
    _fading = null;
    if (giveBack && _faded) {
      _faded = false;
      unawaited(fade?.call(1).catchError((Object _) {}));
    }
  }

  Future<void> _timeUp() async {
    _stopFade(giveBack: false);
    final round = _round;
    final ask = afterSong;
    if (_finishSong && ask != null) {
      _waiting = true;
      var willStop = false;
      try {
        willStop = await ask(() {
          if (round != _round) return;
          _waiting = false;
          if (!_changes.isClosed) _changes.add(0);
        });
      } catch (_) {}
      if (round != _round) return;
      if (willStop) {
        if (!_changes.isClosed) _changes.add(0);
        return;
      }
      _waiting = false;
    }
    try {
      await onFire();
    } catch (_) {}
    // Paused: the volume is back for the next time something plays.
    if (_faded) {
      _faded = false;
      try {
        await fade?.call(1);
      } catch (_) {}
    }
    if (!_changes.isClosed) _changes.add(0);
  }

  void _stopWaiting() {
    if (!_waiting) return;
    _waiting = false;
    cancelAfterSong?.call();
  }

  void dispose() {
    _round++;
    _stopFade(giveBack: true);
    _timer?.cancel();
    _timer = null;
    _endsAt = null;
    _changes.close();
  }
}
