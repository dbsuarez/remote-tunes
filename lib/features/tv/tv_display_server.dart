/// The TV side: waits for a phone, plays the song the phone sends through the TV's own synthesizer and tells the phone where it
/// is. The screen reads [TvDisplay]. See docs/26_TV_MODE.md.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shelf/shelf.dart' show Request, Response;
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../core/file_access.dart';
import '../../core/theme/skin.dart';
import '../karaoke/karaoke_engine.dart';
import '../karaoke/lyric_font.dart' show LyricFont, knownLyricFamily;
import '../karaoke/lyric_look.dart';
import '../karaoke/party_mp3s.dart' show partyMp3FilesIn, partyMp3Kind;
import '../karaoke/lyric_stage.dart' show lyricBreakMs;
import 'cast_player.dart';
import '../karaoke/midi_file.dart';
import '../karaoke/soundfont_store.dart';
import '../karaoke/stage_backdrop.dart';
import 'tv_copy.dart';
import 'tv_log.dart';
import '../youtube/youtube_player.dart';
import 'tv_models.dart';
import 'tv_protocol.dart';
import 'tv_sound.dart';

/// A song of the phone's music playing on the TV.
class TvCast {
  const TvCast({required this.title, required this.artist, this.artUrl, this.durationMs = 0});

  final String title;
  final String artist;
  final String? artUrl;
  final int durationMs;
}

/// What the TV screen shows: nothing yet (the waiting page), or what the phone sent.
class TvDisplay extends ChangeNotifier {
  /// The phone that is connected, or null.
  String? phone;

  /// Its line broke and it is waited for.
  bool away = false;
  MidiFile? file;

  /// The name of the song as the phone knows it (empty: as its file says).
  String songTitle = '';
  String songArtist = '';

  /// How the words are shown (the layout, how they come in, how dark it is behind them), as the phone asked.
  StageBackdrop look = const StageBackdrop(layout: StageLayout.twoLines);

  /// The song was chosen with the TV's own remote (Back then goes to the song list, not out of the phone's link).
  bool karaokeFromTv = false;

  /// The video the phone chose to play behind the karaoke words: an address (streamed) or a file kept on the TV; null: the TV's own background.
  String? bgv;

  /// [bgv] is a picture (BGP), not a video.
  bool bgvPicture = false;

  /// The karaoke song that is singing and the ones waiting (as the phone wrote them).
  String? kNow;
  List<String> kNext = const [];

  /// What the party stage on the phone shows between songs (the idle list or the score), drawn over the TV's screen; null: nothing.
  Map<String, Object?>? party;

  /// How the party's words' rows start afresh after a break and where its countdown dots are (kept while the words are sung,
  /// when [party] is null). Without a party: the rows' own break, dots at the start and after breaks.
  ({int breakMs, ({bool start, bool breaks}) dots}) partyWords = (breakMs: lyricBreakMs, dots: (start: true, breaks: true));

  /// The party's title card as the song starts, shown until the song is [PartyIntro.ms] in (null: none).
  PartyIntro? partyIntro;

  /// The photo collage of the song just sung, shown over everything; null: none.
  Uint8List? collage;

  /// A party on the phone uses this TV (it has told what its stage shows): the number keys of a keyboard type on its keypad.
  bool partyOn = false;

  /// The home screen opens on the Karaoke tab (the last song was chosen there).
  bool lastKaraoke = false;

  /// The tab of the home screen that was open last, and how deep in the library it was (kept while the phone stays).
  String? lastTab;
  List<({String kind, String id, String title})> libraryAt = const [];
  bool playing = false;
  bool done = false;
  int tick = 0;
  String? error;

  /// The song of the phone's music that is playing on the TV, or null.
  TvCast? cast;

  /// How the words of a karaoke song look (the phone's choice).
  LyricLook lyricLook = const LyricLook();

  /// Its words with the time each line is sung, in milliseconds (empty: none found).
  List<(int, String)> castLines = const [];

  /// A party's MP3 is playing: its timed words (null: none is playing).
  List<(int, String)>? mp3Lines;
  bool castTimed = true;

  /// The colours the owner chose on the phone (the last it told).
  Skin skin = Skin.remoteTunes;

  /// What follows the song that is playing, and what that is called.
  List<TvQueueItem> queue = const [];
  String queueName = 'Next in the queue';

  /// The home screen (null: not asked yet or not answered), the search results (null: none) and what the phone typed for the search.
  List<TvRow>? rows;
  List<TvCard>? results;
  final typed = ValueNotifier<String>('');

  /// The lists of the library being browsed, by `kind|id`.
  final lists = <String, TvList>{};

  /// A Tube-oke list the TV is playing itself, or null.
  TvYt? yt;

  /// What became of the log the person sent to the phone (null: nothing to say).
  String? logSaid;

  /// The song is a duet: who sings with whom, and how they take turns (see duet.dart; null: not a duet).
  Map<String, Object?>? duet;

  /// Songs being copied from the phone: done, total, file, n, of; or, once over, over, ok, failed, stopped (null: none).
  Map<String, Object?>? copy;

  /// The sounds (the soundfont) are being got ready: the TV says so at the bottom (a big one takes a slow TV half a minute).
  bool loadingSounds = false;

  /// What the phone has set (the speed, and the key in semitones), to show on the TV.
  double tempo = 1;
  int key = 0;

  /// How loud the guide melody plays, 0 to 100 % (null: the song has none found).
  int? melody;

  /// Where the song is, in milliseconds of the song (the words are timed in these).
  final position = ValueNotifier<int>(0);

  void changed() => notifyListeners();

  @override
  void dispose() {
    position.dispose();
    typed.dispose();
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
    this.castPlayer,
    this.say,
    this.voiceDone,
    this.playSound,
    this.hush,
    this.onSkin,
    this.logOf,
    this.versionOf,
    TvLog? log,
    this.logWait = const Duration(seconds: 10),
    this.wrongWait = const Duration(seconds: 5),
    String Function()? newPin,
    this.pollEvery = const Duration(milliseconds: 100),
    this.holdFor = const Duration(minutes: 6),
    this.copyRoot = remoteTunesRoot,
    this.logFolder = '$remoteTunesRoot/Logs',
    this.files = const FileAccess(),
    this.sound,
  })  : log = log ?? TvLog.instance,
        _newPin = newPin ?? _randomPin,
        pin = (newPin ?? _randomPin)() {
    sound?.addListener(_retune);
  }

  final KaraokeEngine engine;

  /// The TV's own sound settings (see tv_sound.dart; null in tests and on a phone). A change starts the synthesizer again with
  /// them: at once when no song is playing, else when the next song comes. The words wait as long as the bigger room delays the
  /// music.
  final ValueListenable<TvSound>? sound;
  bool _retunePending = false;

  /// The busy passage of "Try it" is playing.
  bool trying = false;

  /// How late the music comes out (its buffer), so the words wait for it.
  int get _lagMs => sound == null ? 0 : sound!.value.lagMs;

  void _retune() {
    if (_stopped) return;
    // A song on the TV (playing or paused) is kept: starting again would lose it.
    if (display.file != null && !display.done) {
      _retunePending = true;
      return;
    }
    unawaited(_restartSynth());
  }

  Future<void> _restartSynth() async {
    _retunePending = false;
    final was = trying;
    try {
      await engine.release();
      await readySounds();
      // Still being tried: on with the new sound at once.
      if (was) await _playTry();
    } catch (e) {
      logProblem('starting the sound again', e);
    }
  }

  /// "Try it": a busy passage at once, with the sound as it is set now. Null when it plays, else why not.
  Future<String?> trySound() async {
    if (display.file != null && !display.done && !trying) return 'A song is on. Try it after this song.';
    try {
      if (_retunePending) {
        _retunePending = false;
        await engine.release();
      }
      await readySounds();
      await _playTry();
      return null;
    } on KaraokeException catch (e) {
      return e.message;
    } catch (e) {
      logProblem('trying the sound', e);
      return 'The sound could not be tried ($e).';
    }
  }

  Future<void> _playTry() async {
    await engine.stop();
    await engine.load(busyTestSong());
    trying = true;
    await engine.play();
  }

  /// Stops "Try it".
  Future<void> stopTry() async {
    if (!trying) return;
    trying = false;
    try {
      await engine.stop();
    } catch (_) {}
  }
  final SoundfontStore store;

  /// Where songs copied from the phone go (see tv_copy.dart), and what tells the room there and whether the app may write.
  final String copyRoot;

  /// Where the TV keeps the logs saved from its party menu (see tv_log_file.dart).
  final String logFolder;
  final FileAccess files;
  TvCopier? _copier;

  /// What was said between the phone and this TV, and what went wrong here.
  final TvLog log;

  /// What the TV sends when its log is wanted (null: only the lines).
  final Future<Map<String, Object?>> Function()? logOf;

  /// This TV app's version, told to each phone that connects (for its log).
  final Future<String> Function()? versionOf;

  /// How long the phone is given to say it kept the log.
  final Duration logWait;
  Timer? _logTimer;

  /// How long no code is taken after the third wrong one, and each one after it.
  Duration wrongWait;
  DateTime? _noCodeUntil;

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

  /// How long a phone whose line broke is waited for, with its song going on.
  final Duration holdFor;

  /// Plays the music the phone casts (null: the TV only does karaoke).
  final CastPlayer? castPlayer;

  /// Says a text aloud (false: there is no voice here), plays the sound at an address, and stops it. Null: the phone does it.
  final Future<bool> Function(String text)? say;

  /// Waits until this TV's voice is done talking (true: it was talking). Null: no voice here (nothing to wait for).
  final Future<bool> Function()? voiceDone;
  final Future<void> Function(String url)? playSound;
  final Future<void> Function()? hush;

  /// Told when the phone sends its colours, to keep them for the next run.
  final void Function(Skin skin)? onSkin;

  // Where the phone's files are (set by a cast), so a cover named by a path can be fetched.
  String? _mediaBase;
  String? _mediaKey;

  /// The four digits the phone is asked for the first time.
  String pin;
  final display = TvDisplay();

  HttpServer? _http;
  WebSocketChannel? _phone;
  Timer? _timer;
  Timer? _hold;

  /// The token of the phone that is connected or waited for.
  String? _token;

  /// The `serial` of the last change that phone made here (null: none, or it is an older version).
  num? _heard;
  bool _busy = false;
  int _wrong = 0;
  late final Set<String> _tokens = tokens ?? <String>{};

  static String _randomPin() => math.Random.secure().nextInt(10000).toString().padLeft(4, '0');

  int get port => _http?.port ?? 0;

  Future<int> start({int port = tvPort}) async {
    // Problems here are told to the phone as they happen.
    TvLog.onProblem = (text) => _send(tvEncode(TvFrom.note, {'text': text}));
    // The phone's address is where the music is fetched from.
    FutureOr<Response> handler(Request request) {
      final info = request.context['shelf.io.connection_info'];
      final remote = info is HttpConnectionInfo ? info.remoteAddress.address : '';
      return webSocketHandler((WebSocketChannel channel, String? _) => _connected(channel, remote), pingInterval: tvPingEvery)(request);
    }

    try {
      _http = await shelf_io.serve(handler, InternetAddress.anyIPv4, port);
    } on SocketException {
      _http = await shelf_io.serve(handler, InternetAddress.anyIPv4, 0);
    }
    await advertise?.call(name, _http!.port);
    return _http!.port;
  }

  /// The phone name of this TV's own party, linked to itself.
  static const selfName = 'This TV';

  /// The party's countdown dots, as [start, breaks] (an older phone sends none: both, as on a machine).
  static ({bool start, bool breaks}) _dotsOf(Object? v) =>
      v is List && v.length == 2 && v[0] is bool && v[1] is bool ? (start: v[0] as bool, breaks: v[1] as bool) : (start: true, breaks: true);

  /// The pass of this TV's own party, linked to itself (kept for this run only).
  String? _selfToken;

  static bool _here(String remote) => remote == '127.0.0.1' || remote == '::1' || remote == 'localhost';

  void _connected(WebSocketChannel channel, String remote) {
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
          if (token is String && (_tokens.contains(token) || token == _selfToken)) {
            give = token;
          } else if (entered is String && entered == pin && _here(remote) && m['name'] == selfName) {
            // This TV's own party: one pass for this run, never saved (a new one each party would pile up in the saved passes).
            give = _selfToken ??= base64Url.encode(List<int>.generate(18, (_) => math.Random.secure().nextInt(256)));
          } else if (_noCodeUntil?.isAfter(DateTime.now()) ?? false) {
            log.add('a phone was turned away: too many wrong codes', sticky: true);
            channel.sink.add(tvEncode(TvFrom.denied, {'why': 'Too many wrong codes. Wait a few seconds and try again.'}));
            await channel.sink.close();
            return;
          } else if (entered is String && entered == pin) {
            give = base64Url.encode(List<int>.generate(18, (_) => math.Random.secure().nextInt(256)));
            _tokens.add(give);
            onTokens?.call(_tokens);
          } else {
            // Too many wrong codes: another code is made, so it cannot be guessed by trying.
            if (++_wrong >= 3) _noCodeUntil = DateTime.now().add(wrongWait);
            if (_wrong >= 5) {
              pin = _newPin();
              _wrong = 0;
              display.changed();
            }
            log.add('a phone was turned away: ${token is String ? 'a pass this TV does not know' : 'a wrong code'}', sticky: true);
            channel.sink.add(tvEncode(TvFrom.denied, {'why': 'That is not the code on the TV.'}));
            await channel.sink.close();
            return;
          }
          allowed = true;
          _wrong = 0;
          final same = give == _token;
          // Another phone than the one waited for starts from the waiting page.
          if (!same && _hold != null) await _leave();
          if (!same) _heard = null;
          final kept = same && (display.file != null || display.cast != null);
          _token = give;
          await _replacePhone(channel, (m['name'] as String?) ?? 'A phone');
          String? version;
          try {
            version = await versionOf?.call();
          } catch (_) {}
          channel.sink.add(tvEncode(TvFrom.welcome, {'token': give, 'tv': name, if (version != null) 'version': version, 'holds': true, if (say != null && playSound != null) 'sounds': true, 'kept': kept, if (_heard != null) 'heard': _heard}));
          return;
        }
        if (!identical(_phone, channel)) return;
        log.message(m, out: false);
        if (m['serial'] case final num n) _heard = n;
        await _command(m, remote);
      },
      onDone: () {
        if (identical(_phone, channel)) _wait();
      },
      onError: (_) {},
    );
  }

  Future<void> _replacePhone(WebSocketChannel channel, String phoneName) async {
    final old = _phone;
    _phone = channel;
    _hold?.cancel();
    _hold = null;
    if (old != null) {
      try {
        // On purpose, so it does not try to take the TV back. (Not awaited: an old line may be dead.)
        old.sink.add(tvEncode(TvFrom.bye));
        unawaited(old.sink.close());
      } catch (_) {}
    }
    log.add('a phone connected: "$phoneName"', sticky: true);
    display
      ..away = false
      ..phone = phoneName
      ..error = null;
    display.changed();
    _timer ??= Timer.periodic(pollEvery, (_) => _poll());
  }

  /// The line broke without a goodbye (a locked phone, a Wi-Fi hiccup): the song goes on while the
  /// phone is waited for.
  void _wait() {
    _phone = null;
    log.add('the line to the phone broke; waiting for it');
    display.away = true;
    display.changed();
    _hold?.cancel();
    _hold = Timer(holdFor, () => unawaited(_leave()));
  }

  /// The phone has gone: the sound stops and the waiting page comes back.
  Future<void> _leave() async {
    _phone = null;
    log.add('the phone has gone');
    _hold?.cancel();
    _hold = null;
    _token = null;
    _heard = null;
    display.away = false;
    unawaited(hush?.call());
    // A party MP3 stops with the phone gone (its music stops just below).
    _mp3Id = null;
    _mp3Timer?.cancel();
    _mp3Timer = null;
    try {
      await engine.stop();
    } catch (e) {
      logProblem('stopping the karaoke', e);
    }
    try {
      await castPlayer?.stop();
    } catch (e) {
      logProblem('stopping the music', e);
    }
    display.cast = null;
    display
      ..phone = null
      ..mp3Lines = null
      ..queue = const []
      ..rows = null
      ..results = null
      ..yt = null
      ..lists.clear()
      ..file = null
      ..karaokeFromTv = false
      ..partyOn = false
      ..partyWords = (breakMs: lyricBreakMs, dots: (start: true, breaks: true))
      ..partyIntro = null
      ..lastKaraoke = false
      ..lastTab = null
      ..libraryAt = const []
      ..bgv = null
      ..kNow = null
      ..kNext = const []
      ..party = null
      ..collage = null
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
    try {
      p?.sink.add(tvEncode(TvFrom.bye));
    } catch (_) {}
    await _leave();
    try {
      unawaited(p?.sink.close());
    } catch (_) {}
  }

  /// The logs saved here that the phone has not got ([have]: the names it has), the newest first, ten at most.
  void _logs(Object? have) {
    final had = {if (have is List) ...have.whereType<String>()};
    final files = <List<String>>[];
    try {
      final dir = Directory(logFolder);
      if (dir.existsSync()) {
        final saved = [
          for (final e in dir.listSync())
            if (e is File && RegExp(r'^log_\d{4}-\d\d-\d\d_\d{6}\.txt$').hasMatch(e.uri.pathSegments.last) && !had.contains(e.uri.pathSegments.last)) e,
        ]..sort((a, b) => b.path.compareTo(a.path));
        for (final f in saved.take(10)) {
          var text = f.readAsStringSync();
          if (text.length > 400000) text = '${text.substring(0, 400000)}\n(cut short)';
          files.add([f.uri.pathSegments.last, text]);
        }
      }
    } catch (e) {
      logProblem('reading the saved logs', e);
    }
    _send(tvEncode(TvFrom.logs, {'files': files}));
  }

  /// Free and total bytes where the copied songs go (null: it cannot be told).
  Future<({int free, int total})?> room() => files.space(copyRoot.substring(0, copyRoot.lastIndexOf('/')));

  /// How much room the TV has and what it has already, for the phone to work out what to copy.
  Future<void> _space() async {
    final writable = await files.canWriteAll();
    final room = await this.room();
    final have = writable ? filesUnder(copyRoot, [...tvCopyFolders, tvCopySoundfonts]) : const <String, int>{};
    _send(tvEncode(TvFrom.space, {
      'writable': writable,
      if (room != null) 'free': room.free,
      if (room != null) 'total': room.total,
      'files': [for (final e in have.entries) [e.key, e.value]],
      // When each changed (a phone of 1.0.159 or later also copies a file changed at the same size).
      if (writable) 'times': timesUnder(copyRoot, [...tvCopyFolders, tvCopySoundfonts]),
    }));
  }

  /// Fetches the files the phone hands out (from the address it is linked from), telling it and the screen how it goes.
  Future<void> _copy(Map<String, Object?> m, String remote) async {
    if (_copier != null) return;
    final port = m['port'], key = m['key'], list = m['files'];
    if (port is! int || key is! String || list is! List) return;
    final todo = <CopyFile>[
      for (final f in list)
        if (f is List && f.length == 3 && f[0] is int && f[1] is String && f[2] is int && !(f[1] as String).contains('..')) (i: f[0] as int, rel: f[1] as String, size: f[2] as int),
    ];
    var problems = 0;
    final copier = TvCopier(
      root: copyRoot,
      base: _base(remote, port),
      key: key,
      files: todo,
      modifiedOf: tvTimesOf(m['times']),
      onProblem: (file, why) {
        if (problems++ < 5) log.add('copy: $file did not come: $why', sticky: true);
      },
      onProgress: (p) {
        final said = {'done': p.done, 'total': p.total, 'file': p.file, 'n': p.n, 'of': p.of};
        display.copy = said;
        display.changed();
        _send(tvEncode(TvFrom.copying, said));
      },
    );
    _copier = copier;
    log.add('copying ${todo.length} files from the phone', sticky: true);
    display.copy = {'done': 0, 'total': todo.fold<int>(0, (s, f) => s + f.size), 'file': '', 'n': 0, 'of': todo.length};
    display.changed();
    ({int ok, int failed}) r;
    try {
      r = await copier.run();
    } catch (e) {
      logProblem('copying from the phone', e);
      r = (ok: 0, failed: todo.length);
    }
    _copier = null;
    log.add('copied from the phone: ${r.ok} came, ${r.failed} did not${copier.stopped ? ' (stopped)' : ''}', sticky: true);
    display.copy = {'over': true, 'ok': r.ok, 'failed': r.failed, 'stopped': copier.stopped};
    display.changed();
    _send(tvEncode(TvFrom.copied, {'ok': r.ok, 'failed': r.failed, 'stopped': copier.stopped, 'why': ?copier.firstProblem}));
    Timer(const Duration(seconds: 40), () {
      if (_copier == null && display.copy?['over'] == true) {
        display.copy = null;
        display.changed();
      }
    });
  }

  Future<void>? _sounds;

  /// How often the phone is told the sounds are still being got ready.
  Duration stillLoadingEvery = const Duration(seconds: 10);

  /// Gets the sounds chosen ready, one at a time: a song that comes while they are being got ready waits for them (they are not
  /// loaded twice at once). A TV's own party starts it when it opens, so the first song does not wait. When it takes a moment the
  /// TV says "Loading the sounds" at the bottom.
  Future<void> readySounds() async {
    for (var going = _sounds; going != null; going = _sounds) {
      await going.then((_) {}, onError: (Object _) {});
    }
    final f = _readySounds();
    _sounds = f;
    try {
      await f;
    } finally {
      if (identical(_sounds, f)) _sounds = null;
    }
  }

  Future<void> _readySounds() async {
    final choice = await store.choice();
    final slow = Timer(const Duration(milliseconds: 300), () {
      if (_stopped) return;
      display.loadingSounds = true;
      display.changed();
    });
    try {
      await engine.prepare(choice);
    } finally {
      slow.cancel();
      // The TV's screen may have closed meanwhile (the app left while a big soundfont loaded).
      if (!_stopped && display.loadingSounds) {
        display.loadingSounds = false;
        display.changed();
      }
    }
  }

  void _send(String frame) {
    try {
      _phone?.sink.add(frame);
    } catch (_) {}
  }

  Future<void> _command(Map<String, Object?> m, String remote) async {
    try {
      switch (m['t']) {
        case TvTo.load:
          // What was on the TV is put away: it would hide the words (and its music would play on).
          await _castStop();
          _ytStop();
          await _mp3End();
          final bytes = Uint8List.fromList(base64.decode(m['bytes'] as String));
          final file = MidiFile.parse(bytes, fallbackTitle: (m['title'] as String?) ?? '');
          // The phone is told the TV is still at it, or it would give up on a big soundfont.
          final busy = Timer.periodic(stillLoadingEvery, (_) => _send(tvEncode(TvFrom.loading)));
          trying = false;
          try {
            // The sound settings changed while the last song played.
            if (_retunePending) {
              _retunePending = false;
              await engine.release();
            }
            await readySounds();
          } finally {
            busy.cancel();
          }
          await engine.load(bytes);
          final look = m['look'];
          display
            ..file = file
            ..songTitle = (m['title'] as String?) ?? ''
            ..songArtist = (m['artist'] as String?) ?? ''
            ..duet = m['duet'] is Map ? Map<String, Object?>.from(m['duet'] as Map) : null
            ..look = StageBackdrop.fromJson({'l': StageLayout.twoLines.name, if (look is Map) ...look})
            ..lyricLook = LyricLook.fromJson(look)
            ..playing = false
            ..done = false
            ..melody = null
            ..tick = 0
            ..error = null;
          // The phone's pixel font, if it chose one (else the TV's usual letters).
          LyricFont.sent = knownLyricFamily(look is Map ? look['lf'] : null) ?? '';
          LyricFont.family.value = knownLyricFamily(LyricFont.sent);
          display.position.value = 0;
          display.changed();
          _send(tvEncode(TvFrom.loaded));
        case TvTo.play:
          // "Next up" said here: Android turns the music down while the voice talks, and brings it up a moment after (the first
          // notes were quiet). The song waits for it.
          if (await voiceDone?.call() ?? false) await Future<void>.delayed(const Duration(milliseconds: 600));
          await engine.play();
        case TvTo.pause:
          await engine.pause();
        case TvTo.stop:
          await engine.stop();
        case TvTo.seek:
          await engine.seek((m['tick'] as num).toInt());
        case TvTo.level:
          await engine.setChannelLevel({for (final c in (m['ch'] as List? ?? const [])) (c as num).toInt()}, (m['v'] as num? ?? 100).toInt());
        case TvTo.tempo:
          display.tempo = (m['v'] as num).toDouble();
          display.changed();
          await engine.setTempo(display.tempo);
        case TvTo.info:
          display.key = (m['key'] as num?)?.toInt() ?? 0;
          // (A phone of 1.0.141 says on or off.)
          display.melody = switch (m['m']) { final int l => l, true => 100, false => 0, _ => null };
          display.changed();
        case TvTo.gain:
          await engine.setGain((m['v'] as num).toDouble());
        case TvTo.cast:
          await _cast(m, remote);
        case TvTo.castState:
          await _castState(m);
        case TvTo.castInfo:
          final c = display.cast;
          if (c != null) {
            display.cast = TvCast(title: (m['title'] as String?) ?? c.title, artist: (m['artist'] as String?) ?? c.artist, artUrl: c.artUrl, durationMs: c.durationMs);
            display.changed();
          }
        case TvTo.castStop:
          await _castStop();
        case TvTo.castNext:
          await _castNext(m, remote);
        case TvTo.castLyrics:
          _castLyrics(m);
        case TvTo.skin:
          final skin = skinFromTv(m);
          if (skin != null) {
            display.skin = skin;
            display.changed();
            onSkin?.call(skin);
          }
        case TvTo.castQueue:
          _castQueue(m);
        case TvTo.catalogue:
          display.rows = _rowsOf(m['rows']);
          display.changed();
        case TvTo.list:
          final key = '${m['kind']}|${m['id']}';
          final list = display.lists.putIfAbsent(key, TvList.new);
          final offset = (m['offset'] as num?)?.toInt() ?? 0;
          // A page that starts where the last one ended is added; one that starts again (the list was asked afresh) replaces it.
          if (offset == 0) list.cards.clear();
          if (offset == list.cards.length) list.cards.addAll(_cardsOf(m['cards']));
          list.total = (m['total'] as num?)?.toInt() ?? list.cards.length;
          list.loading = false;
          display.changed();
        case TvTo.results:
          display.results = _cardsOf(m['cards']);
          display.changed();
        case TvTo.searchText:
          display.typed.value = (m['q'] as String?) ?? '';
        case TvTo.ytPlay:
          await _ytPlay(m);
        case TvTo.ytPause:
          _ytOrders.add(m['on'] == true);
        case TvTo.ytVolume:
          if (m['volume'] case final num v) _ytVolumes.add(v.toDouble().clamp(0, 1));
        case TvTo.ytStop:
          _ytStop();
        case TvTo.mp3Play:
          await _mp3Play(m, remote);
        case TvTo.mp3Pause:
          if (castPlayer case final p? when _mp3Id != null) m['on'] == true ? await p.pause() : await p.play();
        case TvTo.mp3Volume:
          if (castPlayer case final p? when _mp3Id != null && m['volume'] is num) await p.setVolume((m['volume'] as num).toDouble().clamp(0, 1));
        case TvTo.mp3Stop:
          await _mp3End();
        case TvTo.mp3sAsk:
          _send(tvEncode(TvFrom.mp3s, {
            'files': [
              for (final s in partyMp3FilesIn('$copyRoot/$partyMp3Kind'))
                [s.path.split(RegExp(r'[\\/]')).last, () {
                  try {
                    return File(s.path).lengthSync();
                  } catch (_) {
                    return -1;
                  }
                }()],
            ],
          }));
        case TvTo.kqueue:
          display
            ..kNow = m['now'] as String?
            ..kNext = [for (final x in (m['next'] as List? ?? const [])) '$x'];
          display.changed();
        case TvTo.party:
          display.party = const {'idle', 'score', 'wait', 'next', 'count', 'typing', 'music', 'recap'}.contains(m['kind']) ? Map<String, Object?>.from(m) : null;
          // How the rows count and start afresh comes with every kind, also while the words are sung ('none').
          display.partyWords = (breakMs: (m['breakMs'] as num?)?.toInt() ?? lyricBreakMs, dots: _dotsOf(m['dots']));
          display.partyIntro = partyIntroOf(m['intro']);
          display.partyOn = true;
          display.karaokeFromTv = false;
          display.changed();
        case TvTo.collage:
          try {
            display.collage = m['jpg'] is String ? base64Decode(m['jpg'] as String) : null;
          } on FormatException {
            display.collage = null;
          }
          display.changed();
        case TvTo.bgv:
          unawaited(_background(m, remote));
        case TvTo.say:
          unawaited(_sayIt((m['text'] as String?) ?? ''));
        case TvTo.sound:
          if (m['path'] is String) unawaited(playSound?.call('${_base(remote, m['port'])}${m['path']}?k=${m['key']}'));
        case TvTo.hush:
          unawaited(hush?.call());
        case TvTo.logAsk:
          await _giveLog(asked: true);
        case TvTo.logsAsk:
          _logs(m['have']);
        case TvTo.spaceAsk:
          await _space();
        case TvTo.copy:
          unawaited(_copy(m, remote));
        case TvTo.copyStop:
          _copier?.stop();
        case TvTo.access:
          await files.openSettings();
        case TvTo.logSaved:
          _logResult((m['message'] as String?) ?? (m['ok'] == true ? 'The log is on the phone.' : 'The phone could not keep the log.'));
        case TvTo.unload:
          await _unload();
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

  Future<void> _sayIt(String text) async {
    final said = await say?.call(text) ?? false;
    if (said) return;
    log.add('no voice here to say the announcement with');
    _send(tvEncode(TvFrom.unsaid, {'text': text}));
  }

  /// Where the phone's files are.
  static String _base(String remote, Object? port) => 'http://${remote.contains(':') ? '[$remote]' : remote}:$port';

  Future<void> _cast(Map<String, Object?> m, String remote) async {
    final player = castPlayer;
    if (player == null) {
      _report('This TV cannot play music from the phone.');
      return;
    }
    final base = _base(remote, m['port']);
    String? url(Object? path) => path is String && path.isNotEmpty ? '$base$path?k=${m['key']}' : null;
    if (m['port'] != null) {
      _mediaBase = base;
      _mediaKey = m['key'] as String?;
    }
    // A song of the phone is fetched from the phone; an internet or cloud song from where it is.
    final songUrl = m['url'] is String ? m['url'] as String : url(m['path']);
    if (songUrl == null) {
      _report('That song has no address the TV can play.');
      return;
    }
    // Karaoke is put away: the sound is the phone's music now.
    if (display.file != null) {
      try {
        await engine.stop();
      } catch (e) {
        logProblem('stopping the karaoke', e);
      }
      display
        ..file = null
        ..playing = false;
    }
    display
      ..cast = TvCast(
        title: (m['title'] as String?) ?? '',
        artist: (m['artist'] as String?) ?? '',
        artUrl: m['artUrl'] is String ? m['artUrl'] as String : url(m['art']),
        durationMs: (m['durationMs'] as num?)?.toInt() ?? 0,
      )
      ..playing = m['playing'] == true
      ..error = null
      ..castLines = const [];
    display.position.value = (m['positionMs'] as num?)?.toInt() ?? 0;
    display.changed();
    await player.load(songUrl, startMs: display.position.value, play: m['playing'] == true);
  }

  Future<void> _castNext(Map<String, Object?> m, String remote) async {
    final player = castPlayer;
    if (player == null) return;
    final path = m['path'];
    final url = m['url'] is String ? m['url'] as String : (path is String ? '${_base(remote, m['port'])}$path?k=${m['key']}' : null);
    if (url != null) await player.preload(url);
  }

  /// A cover or picture the phone names by a path, as an address the TV can fetch.
  String? _media(Object? path) => path is String && path.isNotEmpty && _mediaBase != null ? '$_mediaBase$path?k=$_mediaKey' : null;

  List<TvCard> _cardsOf(Object? raw) => [
        if (raw is List)
          for (final c in raw)
            if (c is Map && c['id'] != null)
              TvCard(
                kind: (c['kind'] as String?) ?? 'song',
                id: '${c['id']}',
                title: (c['t'] as String?) ?? '',
                sub: (c['sub'] as String?) ?? '',
                artUrl: c['artUrl'] is String ? c['artUrl'] as String : _media(c['art']),
              ),
      ];

  List<TvRow> _rowsOf(Object? raw) => [
        if (raw is List)
          for (final r in raw)
            if (r is Map) TvRow(title: (r['title'] as String?) ?? '', cards: _cardsOf(r['cards'])),
      ];

  void _castQueue(Map<String, Object?> m) {
    final raw = m['items'];
    display.queueName = (m['name'] as String?) ?? 'Next in the queue';
    display.queue = [
      if (raw is List)
        for (final e in raw)
          if (e is Map && e['id'] is num)
            TvQueueItem(id: (e['id'] as num).toInt(), title: (e['t'] as String?) ?? '', artist: (e['a'] as String?) ?? '', artUrl: e['artUrl'] is String ? e['artUrl'] as String : _media(e['art'])),
    ];
    display.changed();
  }

  /// A Tube-oke list: the TV plays it itself (the picture is the YouTube player's). Karaoke and the cast are put away.
  Future<void> _ytPlay(Map<String, Object?> m) async {
    final ids = [
      if (m['ids'] is List)
        for (final v in m['ids'] as List)
          if (v is String && v.isNotEmpty) v,
    ];
    if (ids.isEmpty) return;
    if (display.file != null) {
      try {
        await engine.stop();
      } catch (e) {
        logProblem('stopping the karaoke', e);
      }
      display
        ..file = null
        ..playing = false;
    }
    if (display.cast != null) await _castStop();
    display.yt = TvYt(name: (m['name'] as String?) ?? 'Tube-oke', ids: ids, start: (m['start'] as num?)?.toInt() ?? 0, paused: m['paused'] == true, at: (m['at'] as num?)?.toInt() ?? 0, party: m['party'] == true, volume: ((m['volume'] as num?)?.toDouble() ?? 1).clamp(0, 1));
    display.error = null;
    display.changed();
  }

  /// The person ended the Tube-oke video on the TV.
  void stopYt() {
    final yt = display.yt;
    if (yt != null && yt.party) _send(tvEncode(TvFrom.yt, {'id': yt.ids.first, 'stopped': true}));
    _ytStop();
  }

  final _ytOrders = StreamController<bool>.broadcast();

  final _ytVolumes = StreamController<double>.broadcast();

  /// The phone says how loud the party's video plays (quiet hours).
  Stream<double> get ytVolumes => _ytVolumes.stream;

  /// The phone says the party's video must wait (true) or go on.
  Stream<bool> get ytPauses => _ytOrders.stream;

  /// The phone is told how the party's video goes.
  void ytSaid(YtEvent e) {
    final yt = display.yt;
    if (yt == null || !yt.party) return;
    _send(tvEncode(TvFrom.yt, {
      'id': yt.ids.first,
      if (e.isPlaying != null) 'on': e.isPlaying,
      if (e.position != null) 'at': e.position,
      if (e.ended) 'over': true,
      if (e.problem != null) 'problem': e.problem,
      if (e.code != null) 'code': e.code,
    }));
  }

  // ---- a party's MP3 ----

  String? _mp3Id;
  Timer? _mp3Timer;

  /// Where to play the party's MP3 from: this TV's own copy when it has the same file (by its place under RemoteTunes, or by
  /// its name and size in RemoteTunes/MP3s), else the phone's address, fetched as it plays.
  String? _mp3Source(Map<String, Object?> m, String remote) {
    if (m['file'] case final String f when _here(remote) && File(f).existsSync()) return Uri.file(f).toString();
    final size = (m['size'] as num?)?.toInt() ?? -1;
    bool same(String path) {
      try {
        final f = File(path);
        return f.existsSync() && (size < 0 || f.lengthSync() == size);
      } catch (_) {
        return false;
      }
    }

    if (m['rel'] case final String rel when rel.isNotEmpty && !rel.split('/').contains('..') && same('$copyRoot/$rel')) {
      return Uri.file('$copyRoot/$rel').toString();
    }
    if (m['name'] case final String name when name.isNotEmpty) {
      for (final s in partyMp3FilesIn('$copyRoot/$partyMp3Kind')) {
        if (s.path.split(RegExp(r'[\\/]')).last == name && same(s.path)) return Uri.file(s.path).toString();
      }
    }
    final path = m['path'];
    return path is String && path.isNotEmpty ? '${_base(remote, m['port'])}$path?k=${m['key']}' : null;
  }

  Future<void> _mp3Play(Map<String, Object?> m, String remote) async {
    final id = m['id'];
    if (id is! String) return;
    void tell(Map<String, Object?> what) => _send(tvEncode(TvFrom.yt, {'id': id, ...what}));
    final player = castPlayer;
    final source = _mp3Source(m, remote);
    if (player == null || source == null) return tell({'problem': player == null ? 'This TV cannot play MP3s.' : 'That MP3 cannot be reached.'});
    // What was on the TV is put away.
    await _castStop();
    _ytStop();
    if (display.file != null) {
      try {
        await engine.stop();
      } catch (e) {
        logProblem('stopping the karaoke', e);
      }
      display.file = null;
    }
    final at = (m['at'] as num?)?.toInt() ?? 0;
    final paused = m['paused'] == true;
    _mp3Id = id;
    final raw = m['lines'];
    display
      ..mp3Lines = [
        if (raw is List)
          for (final e in raw)
            if (e is List && e.length == 2 && e[0] is num && e[1] is String) ((e[0] as num).toInt(), e[1] as String),
      ]
      ..songTitle = (m['title'] as String?) ?? ''
      ..songArtist = (m['artist'] as String?) ?? ''
      ..playing = !paused
      ..error = null;
    display.position.value = at * 1000;
    display.changed();
    try {
      await player.load(source, startMs: at * 1000, play: !paused);
      if (m['volume'] case final num v) await player.setVolume(v.toDouble().clamp(0, 1));
    } catch (e) {
      logProblem('playing the party MP3', e);
      if (_mp3Id == id) tell({'problem': 'That MP3 could not be played.'});
      return;
    }
    if (_mp3Id != id) return;
    var started = false, lastAt = -1;
    bool? lastOn;
    _mp3Timer?.cancel();
    _mp3Timer = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (_mp3Id != id) return;
      final ms = player.positionMs, on = player.playing;
      display.position.value = ms;
      if (on) started = true;
      if (started && player.completed) {
        tell({'on': false, 'at': ms ~/ 1000, 'ms': ms, 'over': true});
        unawaited(_mp3End());
        return;
      }
      if (on != lastOn) {
        display.playing = on;
        display.changed();
      }
      if (ms ~/ 1000 != lastAt || on != lastOn) tell({'on': on, 'at': ms ~/ 1000, 'ms': ms});
      lastAt = ms ~/ 1000;
      lastOn = on;
    });
  }

  /// The party's MP3 stops, and its words go.
  Future<void> _mp3End() async {
    if (_mp3Id == null) return;
    _mp3Id = null;
    _mp3Timer?.cancel();
    _mp3Timer = null;
    try {
      await castPlayer?.stop();
    } catch (e) {
      logProblem('stopping the party MP3', e);
    }
    display
      ..mp3Lines = null
      ..playing = false;
    display.changed();
  }

  void _ytStop() {
    if (display.yt == null) return;
    display.yt = null;
    display.changed();
  }

  void _castLyrics(Map<String, Object?> m) {
    if (display.cast == null) return;
    final raw = m['lines'];
    display.castLines = [
      if (raw is List)
        for (final e in raw)
          if (e is List && e.length == 2 && e[0] is num && e[1] is String) ((e[0] as num).toInt(), e[1] as String),
    ];
    display.castTimed = m['timed'] != false;
    display.changed();
  }

  bool _reloading = false;

  Future<void> _castState(Map<String, Object?> m) async {
    final player = castPlayer;
    if (player == null || display.cast == null) return;
    final playing = m['playing'] == true;
    final at = (m['positionMs'] as num?)?.toInt() ?? 0;
    if (player.broken) {
      // The song stopped coming while the phone was away: it is fetched again (told every few seconds, so it is tried until it works).
      if (_reloading) return;
      _reloading = true;
      log.add('the song stopped coming; fetching it again');
      try {
        await player.reload(startMs: at, play: playing);
      } catch (e) {
        logProblem('fetching the song again', e);
      } finally {
        _reloading = false;
      }
      return;
    }
    // The phone's clock is the one: a TV that has drifted is moved back.
    if ((player.positionMs - at).abs() > 1500) await player.seek(at);
    if (playing != player.playing) {
      if (playing) {
        await player.play();
      } else {
        await player.pause();
      }
    }
    display.playing = playing;
    display.changed();
  }

  Future<void> _castStop() async {
    if (display.cast == null) return;
    try {
      await castPlayer?.stop();
    } catch (e) {
      logProblem('stopping the music', e);
    }
    display
      ..cast = null
      ..castLines = const []
      ..queue = const []
      ..playing = false;
    display.position.value = 0;
    display.changed();
  }

  /// Send log: what this TV remembers goes to the phone, which keeps it in a file.
  Future<void> sendLog() async {
    if (_phone == null) return _logResult('No phone is connected.');
    display.logSaid = 'Sending the log…';
    display.changed();
    _logTimer?.cancel();
    _logTimer = Timer(logWait, () => _logResult('The phone did not answer. Update RemoteTunes on it and try again.'));
    await _giveLog(asked: false);
  }

  Future<void> _giveLog({required bool asked}) async {
    var what = <String, Object?>{'name': name, 'lines': log.lines};
    try {
      what = await logOf?.call() ?? what;
    } catch (e) {
      logProblem('reading the log', e);
      // The lines alone will do.
    }
    _send(tvEncode(TvFrom.log, {...what, 'asked': asked}));
  }

  void _logResult(String said) {
    _logTimer?.cancel();
    display.logSaid = said;
    display.changed();
    _logTimer = Timer(const Duration(seconds: 8), () {
      display.logSaid = null;
      display.changed();
    });
  }

  void _report(String message) {
    log.add('problem: $message');
    display.error = message;
    display.changed();
    _send(tvEncode(TvFrom.error, {'message': message}));
  }

  Future<void> _poll() async {
    final player = castPlayer;
    final there = _phone != null || display.away;
    if (player != null && display.cast != null && there) {
      display.position.value = player.positionMs;
      final was = display.playing;
      display.playing = player.playing;
      if (was != display.playing) display.changed();
      return;
    }
    final file = display.file;
    if (_busy || file == null || !there) return;
    _busy = true;
    try {
      final s = await engine.state();
      final tick = s.done ? file.totalTicks : s.tick;
      final moved = tick != display.tick || s.playing != display.playing || s.done != display.done;
      display
        ..tick = tick
        ..playing = s.playing
        ..done = s.done;
      display.position.value = math.max(0, (file.secondsAt(tick) * 1000).round() - _lagMs);
      if (moved) display.changed();
      _send(tvEncode(TvFrom.state, {'playing': s.playing, 'done': s.done, 'tick': tick, 'total': file.totalTicks}));
    } catch (e) {
      logProblem('reading where the song is', e);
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
    } catch (e) {
      logProblem('play or pause', e);
    }
  }

  /// Moves the song [seconds] (negative: back), from the TV's remote.
  Future<void> skip(double seconds) async {
    final file = display.file;
    if (file == null) return;
    try {
      await engine.seek(file.tickAt(file.secondsAt(display.tick) + seconds));
    } catch (e) {
      logProblem('skipping', e);
    }
  }

  /// How many videos the TV keeps when the phone sends them.
  static const _keepVideos = 4;
  int _bgvAsked = 0;

  /// The video behind the words: played from the phone as it goes, or (the phone said `send`) fetched once and kept on the TV.
  Future<void> _background(Map<String, Object?> m, String remote) async {
    final asked = ++_bgvAsked;
    final path = m['path'];
    display.bgvPicture = m['kind'] == 'picture';
    // This TV's own party: the file is here already (only from this device itself).
    if (m['file'] case final String file when _here(remote) && File(file).existsSync()) {
      display.bgv = file;
      display.changed();
      return;
    }
    if (path is! String || path.isEmpty) {
      display.bgv = null;
      display.changed();
      return;
    }
    final url = '${_base(remote, m['port'])}$path?k=${m['key']}';
    if (m['send'] != true) {
      display.bgv = url;
      display.changed();
      return;
    }
    try {
      final name = ((m['name'] as String?) ?? 'video').replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
      final size = (m['size'] as num?)?.toInt() ?? 0;
      final dir = Directory('${Directory.systemTemp.path}${Platform.pathSeparator}tv_bgv')..createSync(recursive: true);
      final file = File('${dir.path}${Platform.pathSeparator}${size}_$name');
      if (!(file.existsSync() && (size == 0 || file.lengthSync() == size))) {
        // Until the copy is there it plays from the phone as it goes (a big video takes minutes to copy on a slow TV).
        if (asked == _bgvAsked) {
          display.bgv = url;
          display.changed();
        }
        final part = File('${file.path}.part');
        final client = HttpClient();
        try {
          final reply = await (await client.getUrl(Uri.parse(url))).close();
          if (reply.statusCode != 200) throw const HttpException('refused');
          await reply.pipe(part.openWrite());
          await part.rename(file.path);
        } finally {
          client.close(force: true);
        }
        final old = dir.listSync().whereType<File>().where((f) => !f.path.endsWith('.part') && f.path != file.path).toList()
          ..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
        for (final f in old.skip(_keepVideos - 1)) {
          try {
            f.deleteSync();
          } catch (_) {}
        }
      }
      if (asked == _bgvAsked) {
        display.bgv = file.path;
        display.changed();
      }
    } catch (e) {
      logProblem('copying the background video', e);
      // No copy: the TV plays it from the phone as it goes.
      if (asked == _bgvAsked) {
        display.bgv = url;
        display.changed();
      }
    }
  }

  /// "Connect to my phone": asks a phone that told the network it is there to connect to this TV. Returns what to tell the person.
  Future<String> callPhone(String host, int port) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      final request = await client.postUrl(Uri.parse('http://${host.contains(':') ? '[$host]' : host}:$port/tv/connect'));
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode({'name': name, 'port': this.port}));
      final reply = await request.close().timeout(const Duration(seconds: 15));
      await reply.drain<void>();
      return switch (reply.statusCode) {
        200 => 'The phone is connecting.',
        403 => 'That phone does not know this TV yet. On the phone, tap the TV button once and type the code.',
        409 => 'That phone is busy with another TV.',
        _ => 'The phone could not reach this TV.',
      };
    } catch (e) {
      logProblem('calling the phone', e);
      return 'The phone did not answer. Open RemoteTunes on it and try again.';
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _unload() async {
    if (display.file != null) {
      try {
        await engine.stop();
      } catch (e) {
        logProblem('stopping the karaoke', e);
      }
    }
    display
      ..file = null
      ..playing = false
      ..done = false
      ..tick = 0
      ..bgv = null
      ..kNow = null
      ..kNext = const []
      ..party = null
      ..partyWords = (breakMs: lyricBreakMs, dots: (start: true, breaks: true))
      ..partyIntro = null
      ..collage = null
      ..partyOn = false
      ..karaokeFromTv = false;
    display.changed();
  }

  /// Back on a song chosen with the TV's remote: the phone is told, the song is put away and the list shows again.
  Future<void> leaveSong() async {
    ask('kstop');
    await _unload();
  }

  /// A song chosen on the TV: the phone sends it and starts it.
  void singFromTv(String what, String id, {bool typed = false}) {
    display
      ..karaokeFromTv = true
      ..lastKaraoke = true;
    ask(what, {'id': id, if (typed) 'typed': true});
  }

  /// Asks the phone to do something only it keeps (the next song, the speed, the key): see `TvFrom.ask`.
  void ask(String what, [Map<String, Object?> more = const {}]) {
    log.message({'t': TvFrom.ask, 'what': what, ...more}, out: true);
    _send(tvEncode(TvFrom.ask, {'what': what, ...more}));
  }

  bool _stopped = false;

  Future<void> stop() async {
    _stopped = true;
    sound?.removeListener(_retune);
    TvLog.onProblem = null;
    LyricFont.sent = null;
    _timer?.cancel();
    _timer = null;
    _logTimer?.cancel();
    await disconnect();
    await castPlayer?.dispose();
    await _http?.close(force: true);
    _http = null;
    display.dispose();
  }
}

/// A party song's title card, as the phone sends it to the TV.
typedef PartyIntro = ({String number, String title, String artist, String singer, int ms});

/// The title card in a party message (null when there is none, or it makes no sense).
PartyIntro? partyIntroOf(Object? v) {
  if (v is! Map) return null;
  final title = v['title'];
  final ms = v['ms'];
  if (title is! String || title.isEmpty || ms is! num || ms <= 0) return null;
  String text(String k) => v[k] is String ? v[k] as String : '';
  return (number: text('number'), title: title, artist: text('artist'), singer: text('singer'), ms: ms.toInt());
}
