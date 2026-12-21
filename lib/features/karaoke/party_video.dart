/// A YouTube song being sung in a party: the video in YouTube's own player, on this phone or on the TV. An MP3 of the party
/// plays the same way, with no picture (the stage's background and its words show instead).
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:just_audio/just_audio.dart';

import '../tv/tv_karaoke_engine.dart';
import '../youtube/youtube_player.dart';

/// Videos YouTube will never play here: taken away or not for other apps.
const _neverPlays = {100, 101, 150};

abstract class PartyVideo extends ChangeNotifier {
  PartyVideo(this.id);

  final String id;

  /// What to show on this screen (null: it plays somewhere else).
  Widget? get view;

  bool playing = true;

  /// It has begun, or has come to its end.
  bool started = false;
  bool ended = false;

  /// Why it cannot be played (null: it can); [never]: not another time either.
  String? problem;
  bool never = false;

  /// Seconds into the video.
  int position = 0;
  bool _closed = false;

  /// Where it is, in ms (an MP3 knows it finer than a video: its words follow it).
  int get positionMs => position * 1000;

  /// An MP3 of the party (no picture of its own: the stage shows its background and words).
  bool get isMp3 => false;

  /// The share of its volume it plays at (quiet hours: see `PartyRules.volumeLimit`).
  double limit = 1;

  /// Karaoke's even loudness for an MP3: the share of its volume that brings a loud song down to the usual level (1: none).
  double even = 1;

  /// Plays at [value] of its volume from now on.
  Future<void> setLimit(double value) async => limit = value;

  Future<void> start({int at = 0, bool paused = false});
  Future<void> play();
  Future<void> pause();

  Future<void> toggle() async {
    playing ? await pause() : await play();
    playing = !playing;
    if (!_closed) notifyListeners();
  }

  /// Ends it and lets the player go.
  @mustCallSuper
  Future<void> close() async => _closed = true; // (Not disposed of: it may be in the middle of telling that it ended.)

  void _heard({bool? on, int? at, bool over = false, String? wrong, int? code}) {
    if (_closed || ended || problem != null) return;
    if (on != null) playing = on;
    if (on == true) started = true;
    if (at != null) position = at;
    if (over && started) ended = true;
    if (wrong != null) {
      problem = wrong;
      never = _neverPlays.contains(code);
    }
    notifyListeners();
  }
}

class PhoneVideo extends PartyVideo {
  PhoneVideo(super.id, {YtPlayer Function()? makePlayer}) : _player = (makePlayer ?? WebViewYtPlayer.new)() {
    _sub = _player.events.listen((e) {
      // The player forgets the volume while a video is got ready: it is told again once it plays.
      if (e.isPlaying == true && (!playing || !started) && limit < 1) unawaited(_player.setVolume(limit));
      _heard(on: e.isPlaying, at: e.position, over: e.ended, wrong: e.problem, code: e.code);
    });
  }

  @override
  Future<void> setLimit(double value) async {
    if (value == limit) return;
    limit = value;
    await _player.setVolume(value);
  }

  final YtPlayer _player;
  late final StreamSubscription<YtEvent> _sub;

  @override
  Widget get view => _player.view;

  @override
  Future<void> start({int at = 0, bool paused = false}) => _player.load(YtRequest(videos: [id], at: at, paused: paused));

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> close() async {
    if (_closed) return;
    unawaited(_sub.cancel());
    _player.dispose();
    await super.close();
  }
}

class TvVideo extends PartyVideo {
  TvVideo(super.id, this.tv, {required this.title}) {
    _sub = tv.videoEvents.listen((m) {
      if (m['id'] != null && m['id'] != id) return;
      if (m['stopped'] == true) {
        stopped = true;
        if (!_closed) notifyListeners();
        return;
      }
      if (m['ms'] case final num ms) _ms = ms.toInt();
      _heard(on: m['on'] as bool?, at: (m['at'] as num?)?.toInt(), over: m['over'] == true, wrong: m['problem'] as String?, code: (m['code'] as num?)?.toInt());
    });
  }

  // Where it is in ms, when the TV says (an MP3 does).
  int? _ms;

  @override
  int get positionMs => _ms ?? super.positionMs;

  final TvKaraokeEngine tv;
  final String title;
  late final StreamSubscription<Map<String, Object?>> _sub;

  /// Stop was pressed on the TV's remote.
  bool stopped = false;

  @override
  Widget? get view => null;

  @override
  Future<void> start({int at = 0, bool paused = false}) async => tv.playVideo(id, title, at: at, paused: paused, volume: limit);

  @override
  Future<void> setLimit(double value) async {
    if (value == limit) return;
    limit = value;
    tv.videoVolume(value);
  }

  @override
  Future<void> play() async => tv.pauseVideo(false);

  @override
  Future<void> pause() async => tv.pauseVideo(true);

  @override
  Future<void> close() async {
    if (_closed) return;
    tv.stopVideo();
    unawaited(_sub.cancel());
    await super.close();
  }
}

/// An MP3 of the party played on this phone, from its file.
class PhoneAudio extends PartyVideo {
  PhoneAudio(super.id, this.file, {AudioPlayer Function()? makePlayer}) : _player = (makePlayer ?? AudioPlayer.new)() {
    _subs = [
      _player.playerStateStream.listen((s) {
        if (s.processingState == ProcessingState.completed) {
          _heard(on: false, over: true);
        } else {
          _heard(on: s.playing && s.processingState != ProcessingState.idle);
        }
      }, onError: (Object e) => _heard(wrong: 'That MP3 could not be played.')),
      _player.positionStream.listen((p) {
        _ms = p.inMilliseconds;
        _heard(at: p.inSeconds);
      }),
    ];
  }

  final String file;
  final AudioPlayer _player;
  late final List<StreamSubscription<Object?>> _subs;
  int _ms = 0;

  @override
  bool get isMp3 => true;

  @override
  int get positionMs => _ms;

  @override
  Widget? get view => null;

  @override
  Future<void> setLimit(double value) async {
    if (value == limit) return;
    limit = value;
    await _player.setVolume(value);
  }

  @override
  Future<void> start({int at = 0, bool paused = false}) async {
    try {
      await _player.setFilePath(file, initialPosition: Duration(seconds: at));
      await _player.setVolume(limit);
      if (!paused) unawaited(_player.play());
    } catch (_) {
      _heard(wrong: 'That MP3 could not be played.');
    }
  }

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> close() async {
    if (_closed) return;
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    unawaited(_player.dispose());
    await super.close();
  }
}

/// A party's MP3 played by the TV (its own copy, or fetched from this phone), with its timed words over the TV's background.
class TvAudio extends TvVideo {
  TvAudio(super.id, super.tv, {required super.title, required this.file, required this.artist, required this.lines});

  final String file, artist;
  final List<(int, String)> lines;

  @override
  bool get isMp3 => true;

  @override
  Future<void> start({int at = 0, bool paused = false}) =>
      tv.playMp3(id, file, title: title, artist: artist, lines: lines, at: at, paused: paused, volume: limit);

  @override
  Future<void> setLimit(double value) async {
    if (value == limit) return;
    limit = value;
    tv.mp3Volume(value);
  }

  @override
  Future<void> play() async => tv.pauseMp3(false);

  @override
  Future<void> pause() async => tv.pauseMp3(true);

  @override
  Future<void> close() async {
    if (_closed) return;
    tv.stopMp3();
    await super.close();
  }
}
