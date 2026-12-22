/// The phone side: a [KaraokeEngine] whose sound is made by a TV. The karaoke player does not know the difference; it asks to play,
/// seek, change the speed, and reads where the TV says the song is. See docs/26_TV_MODE.md.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io' show File;
import 'dart:typed_data';

import '../karaoke/karaoke_engine.dart';
import '../karaoke/karaoke_prefs.dart';
import '../karaoke/party_mp3s.dart' show partyMp3Key;
import '../karaoke/soundfont_store.dart';
import 'cast_file_server.dart';
import 'tv_copy.dart' show remoteTunesRoot;
import 'tv_link.dart';
import 'tv_protocol.dart';
import 'tv_log.dart';

class TvKaraokeEngine implements KaraokeEngine {
  TvKaraokeEngine(this.link, {this.onRelease, this.look = tvLook, this.local = false}) {
    _sub = link.messages.listen(_hear);
    _again = link.back.listen(_cameBack);
    // A TV that is gone for good: nothing is sent to it any more, so the files this phone was handing out are closed too.
    unawaited(link.lost.then((_) {
      _gone();
      return _files?.stop();
    }));
  }

  final TvLink link;

  /// The TV is this very device (a TV's own party): a background is given by its file, nothing is served or copied.
  final bool local;

  /// The link is lent by the music (see `MusicCast.karaokeEngine`): told when karaoke is done with it. Null: the link is this engine's own.
  final void Function()? onRelease;

  /// How the TV shows the words.
  final Future<Map<String, Object?>> Function() look;
  bool _released = false;

  void _tell(String kind, [Map<String, Object?> data = const {}]) {
    if (!_released) link.send(kind, data);
  }
  late final StreamSubscription<Map<String, Object?>> _sub;
  late final StreamSubscription<bool> _again;

  // What the TV was asked, to ask it again after a break.
  Uint8List? _midi;
  Map<String, Object?> _about = const {};
  Map<String, Object?>? _party;
  Map<String, Object?>? _queue;
  Map<String, Object?> _bgv = const {};

  /// The song that is loaded next, as the phone knows it.
  ({String title, String artist}) song = (title: '', artist: '');

  /// The duet the song loaded next is (see duet.dart; null: none): the TV shares the lines out the same way.
  Map<String, Object?>? duet;
  bool _wantPlaying = false;
  DateTime _pressed = DateTime.now();
  double _tempo = 1;
  int _key = 0;
  double? _gain;

  /// The line to the TV broke and is there again.
  void _cameBack(bool sendSong) {
    final party = _party, queue = _queue;
    if (party != null) _tell(TvTo.party, party);
    if (queue != null) _tell(TvTo.kqueue, queue);
    if (sendSong) _tell(TvTo.bgv, _bgv);
    final yt = _yt;
    if (yt != null && sendSong) _tell(TvTo.ytPlay, yt);
    final mp3 = _mp3;
    if (mp3 != null && sendSong) _tell(TvTo.mp3Play, mp3);
    final midi = _midi;
    if (midi == null) return;
    if (sendSong) {
      link.send(TvTo.load, {'bytes': base64.encode(midi), ..._about});
      link.send(TvTo.seek, {'tick': _state.tick});
    }
    link.send(TvTo.tempo, {'v': _tempo});
    link.send(TvTo.info, {'key': _key, 'm': _melody});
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
  final _videos = StreamController<Map<String, Object?>>.broadcast();

  /// How the party's video goes on the TV (see `TvFrom.yt`).
  Stream<Map<String, Object?>> get videoEvents => _videos.stream;

  // The video the TV was asked to play, to ask it again after a break.
  Map<String, Object?>? _yt;

  /// The TV plays a YouTube video of the party itself.
  void playVideo(String id, String title, {int at = 0, bool paused = false, double volume = 1}) {
    _midi = null;
    _tell(TvTo.ytPlay, _yt = {'name': title, 'ids': [id], 'party': true, 'at': at, 'paused': paused, if (volume < 1) 'volume': volume});
  }

  /// The party's video plays at [volume] of its sound (quiet hours).
  void videoVolume(double volume) {
    if (_yt != null) _yt = {..._yt!, 'volume': volume};
    _tell(TvTo.ytVolume, {'volume': volume});
  }

  void pauseVideo(bool on) {
    if (_yt != null) _yt = {..._yt!, 'paused': on};
    _tell(TvTo.ytPause, {'on': on});
  }

  void stopVideo() {
    _yt = null;
    _tell(TvTo.ytStop);
  }

  // The party's MP3 the TV was asked to play, to ask it again after a break.
  Map<String, Object?>? _mp3;

  /// The TV plays a party's MP3 ([id] its place in the queue, [file] on this phone), with its timed [lines] over the
  /// background: its own copy when it has the same file, else fetched from here as it plays.
  Future<void> playMp3(String id, String file, {required String title, required String artist, required List<(int, String)> lines, int at = 0, bool paused = false, double volume = 1}) async {
    _midi = null;
    _yt = null;
    final name = file.split(RegExp(r'[\\/]')).last;
    var where = <String, Object?>{};
    var size = -1;
    try {
      size = await File(file).length();
      if (local) {
        where = {'file': file};
      } else {
        final files = _files ??= CastFileServer(null);
        await files.start();
        where = files.bgvAt(file);
      }
    } catch (e) {
      logProblem('sending the party MP3', e);
    }
    if (_released) return;
    final rel = file.startsWith('$remoteTunesRoot/') ? file.substring(remoteTunesRoot.length + 1) : null;
    _tell(TvTo.mp3Play, _mp3 = {
      'id': id,
      ...where,
      'name': name,
      'size': size,
      'rel': ?rel,
      'title': title,
      'artist': artist,
      'lines': [for (final (ms, text) in lines) [ms, text]],
      'at': at,
      'paused': paused,
      if (volume < 1) 'volume': volume,
    });
  }

  void mp3Volume(double volume) {
    if (_mp3 != null) _mp3 = {..._mp3!, 'volume': volume};
    _tell(TvTo.mp3Volume, {'volume': volume});
  }

  void pauseMp3(bool on) {
    if (_mp3 != null) _mp3 = {..._mp3!, 'paused': on};
    _tell(TvTo.mp3Pause, {'on': on});
  }

  void stopMp3() {
    _mp3 = null;
    _tell(TvTo.mp3Stop);
  }

  /// The MP3s the TV has (see `partyMp3Key`; null: it has not said yet).
  Set<String>? mp3sOnTv;

  /// Asks the TV which MP3s it has (the answer fills [mp3sOnTv]).
  void askMp3s() => _tell(TvTo.mp3sAsk);

  /// The TV can say a text and play a sound itself (false: an older version, or it is gone).
  bool get makesSounds => !isLost && !link.isDown && link.makesSounds;

  final _unsaid = StreamController<String>.broadcast();

  /// What the TV was asked to say and could not.
  Stream<String> get unsaid => _unsaid.stream;

  /// The TV says [text] aloud.
  void say(String text) => _tell(TvTo.say, {'text': text});

  /// The TV plays the sound at [path] on this phone.
  Future<void> playSound(String path) async {
    if (_released) return;
    try {
      final files = _files ??= CastFileServer(null);
      await files.start();
      _tell(TvTo.sound, files.bgvAt(path));
    } catch (e) {
      logProblem('sending a sound', e);
    }
    if (_released) await _files?.stop();
  }

  /// That sound stops.
  void hush() => _tell(TvTo.hush);

  /// What the person pressed on the TV's remote that the phone must do (`TvFrom.ask`: next, previous, tempoUp, tempoDown, keyUp, keyDown).
  Stream<String> get asks => _asks.stream;

  /// Tells the TV what the party stage shows between songs (see `TvTo.party`).
  void tellParty(Map<String, Object?> what) => _tell(TvTo.party, _party = what);

  /// The TV shows the photo collage of the song just sung (null: it goes).
  void tellCollage(Uint8List? jpg) => _tell(TvTo.collage, {if (jpg != null) 'jpg': base64Encode(jpg)});

  /// Tells the TV what is sung and what waits.
  void tellQueue(String? now, List<String> next) => _tell(TvTo.kqueue, _queue = {'now': now, 'next': next});

  CastFileServer? _files;
  String? _video;

  /// The video (or, [picture], the picture) behind the words on the phone shows behind them on the TV too, when the owner wants
  /// that (null, or the setting is off: the TV's own background).
  Future<void> tellVideo(String? path, {bool picture = false}) async {
    if (_released || path == _video) return;
    _video = path;
    Map<String, Object?> said = const {};
    final set = await tvBgvSettings();
    // (The setting is for a phone sending its video to a TV: the TV's own party always shows the video it picked.)
    if (path != null && !set.use && !local) TvLog.instance.add('background: not sent, Background on the TV is off');
    if (path != null && local) {
      said = {'file': path, 'name': path.split(RegExp(r'[\\/]')).last, if (picture) 'kind': 'picture'};
    } else if (path != null && set.use) {
      try {
        final files = _files ??= CastFileServer(null);
        await files.start();
        said = {...files.bgvAt(path), 'name': path.split(RegExp(r'[\\/]')).last, 'size': await File(path).length(), 'send': set.send, if (picture) 'kind': 'picture'};
      } catch (e) {
        logProblem('sending the background video', e);
        // The song goes on without the video.
      }
    }
    // Another was asked for meanwhile, or the TV was let go.
    if (_released) {
      await _files?.stop();
      return;
    }
    if (_video != path) return;
    _tell(TvTo.bgv, _bgv = said);
  }

  Future<void> get lost => link.lost;
  bool get isLost => _released || link.isLost;

  /// Connects to the TV (see [TvLink.connect]).
  static Future<TvKaraokeEngine> connect(String host, int port, {required String phoneName, String? pin, String? token, bool local = false}) async =>
      TvKaraokeEngine(await TvLink.connect(host, port, phoneName: phoneName, pin: pin, token: token), local: local);

  /// Since when the new song is loaded, while the TV has not said anything of it yet.
  DateTime? _newSong;

  void _hear(Map<String, Object?> m) {
    switch (m['t']) {
      case TvFrom.state:
        // Of the song before: it is not the end of the new one. (A TV that calls the new one done for seconds means it.)
        if (_loading != null) return;
        if (_newSong case final since?) {
          if (m['done'] == true && DateTime.now().difference(since) < const Duration(seconds: 3)) return;
          _newSong = null;
        }
        // Paused with the TV's own remote: after a break it must not start by itself. What was just pressed here goes first.
        if (DateTime.now().difference(_pressed) > const Duration(seconds: 45)) _wantPlaying = m['playing'] == true;
        _state = KaraokeState(playing: m['playing'] == true, done: m['done'] == true, tick: (m['tick'] as num?)?.toInt() ?? 0, totalTicks: (m['total'] as num?)?.toInt() ?? 0);
      case TvFrom.ask:
        final what = m['what'];
        if (what is String) _asks.add(what);
      case TvFrom.mp3s:
        mp3sOnTv = {
          if (m['files'] is List)
            for (final f in m['files'] as List)
              if (f is List && f.length == 2 && f[0] is String && f[1] is num) partyMp3Key(f[0] as String, (f[1] as num).toInt()),
        };
      case TvFrom.yt:
        final yt = _yt, mp3 = _mp3;
        if (yt == null && mp3 == null) return;
        if (yt != null && m['at'] is num) _yt = {...yt, 'at': m['at'], 'paused': m['on'] == false};
        if (mp3 != null && m['id'] == mp3['id'] && m['at'] is num) _mp3 = {...mp3, 'at': m['at'], 'paused': m['on'] == false};
        _videos.add(m);
      case TvFrom.loading:
        _stillLoading = DateTime.now();
      case TvFrom.loaded:
        if (_loading case final c?) {
          _state = const KaraokeState();
          _newSong = DateTime.now();
          c.complete();
        }
        _loading = null;
      case TvFrom.unsaid:
        if (m['text'] case final String text) _unsaid.add(text);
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

  /// How long a song sent is waited for without a word from the TV.
  Duration answerWait = const Duration(seconds: 30);

  /// When the TV last said it was still getting the sounds ready.
  DateTime? _stillLoading;

  @override
  Future<void> load(Uint8List midi) async {
    _stillLoading = null;
    if (isLost) throw const KaraokeException('The TV went away.');
    final wait = Completer<void>();
    _loading = wait;
    _state = const KaraokeState();
    _midi = midi;
    _yt = null;
    _wantPlaying = false;
    // A failure may come before it is waited for.
    unawaited(wait.future.then((_) {}, onError: (Object _) {}));
    final about = song;
    final shown = await look().catchError((Object _) => const <String, Object?>{});
    _about = {if (about.title.isNotEmpty) 'title': about.title, if (about.artist.isNotEmpty) 'artist': about.artist, 'look': shown, if (duet != null) 'duet': duet};
    _tell(TvTo.load, {'bytes': base64.encode(midi), ..._about});
    try {
      while (true) {
        try {
          await wait.future.timeout(answerWait);
          return;
        } on TimeoutException {
          // A TV still getting the sounds ready says so (a big soundfont takes a slow one half a minute or more): it is waited for.
          final heard = _stillLoading;
          if (heard != null && DateTime.now().difference(heard) < answerWait) continue;
          // With the line broken it is sent again once the TV is back, or the TV is lost.
          if (!link.isDown) throw const KaraokeException('The TV did not answer.');
        }
      }
    } finally {
      if (identical(_loading, wait)) _loading = null;
    }
  }

  @override
  Future<void> play() async {
    _wantPlaying = true;
    _pressed = DateTime.now();
    _tell(TvTo.play);
  }

  @override
  Future<void> pause() async {
    _wantPlaying = false;
    _pressed = DateTime.now();
    _tell(TvTo.pause);
  }

  @override
  Future<void> stop() async {
    _wantPlaying = false;
    _tell(TvTo.stop);
  }

  @override
  Future<void> seek(int tick) async {
    _state = KaraokeState(playing: _state.playing, done: false, tick: tick, totalTicks: _state.totalTicks);
    _tell(TvTo.seek, {'tick': tick});
  }

  @override
  Future<void> setTempo(double factor) async => _tell(TvTo.tempo, {'v': _tempo = factor});

  /// Tells the TV the key the song is in (it is shown there).
  void tellKey(int semitones) => _tell(TvTo.info, {'key': _key = semitones, 'm': _melody});

  /// Tells the TV whether the guide melody plays (null: the song has none that can be turned off).
  void tellMelody(int? level) => _tell(TvTo.info, {'key': _key, 'm': _melody = level});
  int? _melody;

  @override
  Future<void> setGain(double gain) async => _tell(TvTo.gain, {'v': _gain = gain});

  @override
  Future<void> setChannelLevel(Set<int> channels, int level) async => _tell(TvTo.level, {'ch': channels.toList()..sort(), 'v': level});

  @override
  Future<KaraokeState> state() async => _state;

  @override
  Future<void> release() async {
    if (_released) return;
    _released = true;
    _gone();
    await _sub.cancel();
    await _again.cancel();
    if (onRelease case final back?) {
      back();
    } else {
      await link.release();
    }
    await _files?.stop();
    await _asks.close();
    await _videos.close();
    await _unsaid.close();
  }
}
