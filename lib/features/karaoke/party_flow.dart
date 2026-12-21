/// One song after the other, in a party: the next one waiting is opened, announced, counted in, sung, scored, and the one after
/// it follows. It knows nothing of the screen: the stage draws what it says here, and is told of each change.
library;

import 'dart:async';
import 'dart:math' show min;

import 'package:flutter/foundation.dart';

import '../tv/tv_karaoke_engine.dart';
import '../tv/tv_log.dart';
import 'announce_speech.dart';
import 'karaoke_engine.dart';
import 'karaoke_intake.dart' show customNumberOf;
import 'karaoke_library.dart' show songNameOf;
import 'karaoke_reservations.dart';
import 'duet.dart';
import 'karaoke_session.dart';
import 'key_memory.dart';
import 'lyric_look.dart';
import 'lyric_stage.dart';
import 'machine_numbers.dart' show shownNumber;
import 'melody_memory.dart';
import 'midi_file.dart';
import 'party_mp3s.dart' show PartyMp3Play, isPartyMp3;
import 'party_rules.dart';
import 'party_server.dart';
import 'party_texts.dart';
import 'party_video.dart';
import 'party_youtube.dart';
import 'party_history.dart';
import 'score_sound.dart';
import 'song_pack.dart' show readSongBytes;
import 'soundfont_store.dart';

/// What the stage is doing: nothing ([select]), getting a song ready ([next], [count], [opening]), [singing] it, waiting a moment
/// after its end ([ending]), showing its [score].
enum PartyStep { select, next, count, opening, singing, ending, score }

/// A moment the screen has something of its own to do at.
enum PartyMoment {
  /// A song was picked and is being opened.
  opening,

  /// It could be opened: its words are known.
  opened,

  /// It plays.
  singing,

  /// It is over (or was stopped).
  ended,

  /// Its score shows.
  score,
}

/// How long the last note rings before the song is taken as ended.
const ringMs = 1000;

/// When the song is over, in ms of the song, and whether the music has to be faded out then: [afterWords] seconds after its last
/// word (0: not before the music ends), or a moment after its last note. Null: when the file ends.
({int ms, bool fade})? songEnd({int? lastWordMs, required int lastNoteMs, required int afterWords}) {
  final words = lastWordMs == null || afterWords <= 0 ? null : lastWordMs + afterWords * 1000;
  final notes = lastNoteMs <= 0 ? null : lastNoteMs + ringMs;
  if (words != null && (notes == null || words < notes)) return (ms: words, fade: true);
  return notes == null ? null : (ms: notes, fade: false);
}

/// The first word after each break of [breakMs] or longer without a word, in ms of the song.
List<int> wordsAfterBreaks(List<StageLine> lines, int breakMs) {
  final found = <int>[];
  int? last;
  for (final line in lines) {
    for (final w in line.words) {
      if (w.text.trim().isEmpty) continue;
      if (last != null && w.ms - last >= breakMs) found.add(w.ms);
      last = w.ms;
    }
  }
  return found;
}

/// The stretches of music without words (from, to: ms of the song) the instrumental timer counts down: before the first word, and each
/// break of [breakMs] or more. A break starts a little after its last word ([after]: that word is still being sung).
List<(int, int)> musicStretches(List<StageLine> lines, int breakMs, {int after = 1500}) {
  final found = <(int, int)>[];
  int? last;
  for (final line in lines) {
    for (final w in line.words) {
      if (w.text.trim().isEmpty) continue;
      if (last == null) {
        if (w.ms >= breakMs) found.add((0, w.ms));
      } else if (w.ms - last >= breakMs) {
        found.add((last + after, w.ms));
      }
      last = w.ms;
    }
  }
  return found;
}

class PartyFlow extends ChangeNotifier {
  PartyFlow({
    required this.phone,
    required this.tv,
    required this.store,
    required this.reservations,
    required this.rules,
    required this.byPath,
    required this.history,
    required this.say,
    required this.onMoment,
    required this.announceFor,
    required this.cheerAfter,
    required this.afterScore,
    this.onNow,
    this.speak,
    this.voiceDone,
    this.playScore,
    this.playCheer,
    this.makeVideo,
    this.onVideo,
    this.mp3,
    this.makeAudio,
  }) {
    unawaited(_findHit());
  }

  /// What makes the sound: the TV when there is one, else this phone.
  final KaraokeEngine phone;
  final TvKaraokeEngine? Function() tv;
  final SoundfontStore store;
  final KaraokeReservations reservations;
  final PartyRules rules;
  final Map<String, PartySong> byPath;

  /// Where what was sung is kept.
  final PartyHistory history;

  /// Shows a short message.
  final void Function(String text) say;
  final void Function(PartyMoment moment) onMoment;

  /// Makes the player of a YouTube song on this phone (a test has its own).
  final PartyVideo Function(String id)? makeVideo;

  /// A YouTube song was sung to its end ([bad] false), or can never be played.
  final void Function(String id, {required bool bad})? onVideo;

  /// The party's MP3s: their files and words (null: none at this party).
  final PartyMp3Play? mp3;

  /// Makes the player of an MP3 ([path] in the queue, [file] to play) on this phone (a test has its own).
  final PartyVideo Function(String path, String file)? makeAudio;

  // See [PartyStageScreen] for these.
  final Duration announceFor, cheerAfter, afterScore;

  /// How long the end of a song without a score stays before the next one (null: a moment). The photo collage asks for longer.
  Duration? Function()? holdUnscored;
  final ValueChanged<String?>? onNow;
  final Future<void> Function(String text)? speak;

  /// Waits until the phone's voice is done talking (true: it was talking; see [voiceDoneHere]).
  final Future<bool> Function()? voiceDone;

  /// While the phone's voice talks, Android turns the music down, and brings it back up a moment after: a song started then began
  /// quiet. The song waits for the voice to finish, and this long after.
  static const voiceGap = Duration(milliseconds: 600);

  /// After "Next up", said on this phone: waits for the voice to finish (and the music to be let back up).
  Future<void> _voiceQuiet() async {
    if (!rules.announceSpeak || _tvSounds != null) return;
    if (await (voiceDone ?? voiceDoneHere)()) await Future<void>.delayed(voiceGap);
  }
  final Future<void> Function()? playScore;

  /// Plays the sound after a score of this (a test counts them; null: the sound of its level from the Applause folder).
  final Future<void> Function(int score)? playCheer;

  /// Who sings what (null: nobody), where the song is (ms), the number of the countdown (0: none) and the "Next up" showing.
  final now = ValueNotifier<({String title, String singer})?>(null);
  final position = ValueNotifier<int>(0);
  final count = ValueNotifier<int>(0);

  /// The instrumental timer: the seconds of music left before the words, of how many (null: words are being sung, or it is off).
  final instrumental = ValueNotifier<({int left, int of})?>(null);

  /// A long break in the singing (not the music before the first word: the song's name shows then anyway): the song, who sings
  /// it and who is next, shown again until the words come back. null: no break, or it is off.
  final pause = ValueNotifier<PartyPause?>(null);

  /// Near the end of a song: the next singer is called to get ready (who, and the song they sing). null: not now, or off.
  final getReady = ValueNotifier<({String singer, String title})?>(null);
  String? _calledFor;
  List<(int, int)> _stretches = const [];
  int _stretchesFor = -1;
  List<StageLine>? _stretchesOf;
  final announcing = ValueNotifier<({String singer, String title, String artist})?>(null);

  KaraokeSession? _session;
  KaraokeSession? get session => _session;

  /// The YouTube song being sung (then there is no [session]).
  PartyVideo? _video;
  PartyVideo? get video => _video;

  bool get playing => _result == null && (_video?.playing ?? _session?.playing ?? false);

  /// Whether what is being sung can be made to wait, or to go on.
  bool get canPause {
    if (_result != null) return false;
    if (_video != null) return !_loading;
    final s = _session;
    return s != null && !s.loading && !s.done;
  }

  Future<void> togglePlay() async {
    if (_result != null) return;
    if (_video case final v?) return v.toggle();
    final s = _session;
    if (s != null && !s.loading) await s.togglePlay();
  }
  PartySong? _song;
  PartySong? get song => _song;
  List<StageLine> _lines = const [];

  /// The duet being sung, as the TV is told it (null: none). See duet.dart.
  Map<String, Object?>? _duet;
  List<StageLine> get lines => _lines;

  /// The first word after each long stretch of music, in ms of the song.
  List<int> _breaks = const [];
  int _breaksFor = 0;

  /// The words after the long breaks (found again when the setting changes).
  List<int> _wordsAfterBreaks() {
    if (_breaksFor != rules.breakSeconds) {
      _breaksFor = rules.breakSeconds;
      _breaks = wordsAfterBreaks(_lines, _breaksFor * 1000);
    }
    return _breaks;
  }
  bool _loading = false;
  bool get loading => _loading;
  SongResult? _result;
  SongResult? get result => _result;

  /// The songs sung lately, the last one first.
  List<String> get recent => _recent;
  final List<String> _recent = [];

  String? _error;
  bool _finishing = false;
  bool _fading = false;
  bool _starting = false;
  bool get starting => _starting;
  bool _gone = false;

  /// The result that waits a moment before its card shows.
  SongResult? _pending;
  Timer? _revealTimer;
  Timer? _advance;
  Timer? _cheerTimer;
  ScoreSound? _scoreSound;

  /// When the score sound crashes (ms), for "With the drum roll"; looked up as the party starts and after each score.
  int? _hitMs;

  Future<void> _findHit() async {
    final ms = await scoreSoundHitMs();
    if (!_gone) _hitMs = ms;
  }

  /// How long the digits spin (or the number counts up): as chosen, or with the drum roll until its crash (4 s with no score
  /// sound or one that cannot be read).
  int get scoreCountMs {
    if (rules.scoreCountMs != PartyRules.scoreWithDrum) return rules.scoreCountMs;
    final hit = _hitMs;
    return hit == null || hit < 1500 ? 4000 : min(hit, 10000);
  }
  ScoreSound? _cheerSound;

  // How much of the song was skipped over (ms): the position jumped ahead while it played.
  int _skippedMs = 0;
  int _lastMs = 0;

  /// Nothing is being sung, opened or scored.
  bool get idle => _song == null && !_starting && _result == null;

  PartyStep get step {
    if (_result != null) return PartyStep.score;
    if (_song == null) return PartyStep.select;
    if (announcing.value != null) return PartyStep.next;
    if (count.value > 0) return PartyStep.count;
    if (_loading) return PartyStep.opening;
    return _pending != null ? PartyStep.ending : PartyStep.singing;
  }

  /// Tells the stage what moment the song is at. What the stage does about it (photos, the info line...) never fails the song:
  /// a song that plays must not be taken for one that could not be opened.
  void _moment(PartyMoment m) {
    try {
      onMoment(m);
    } catch (e) {
      logProblem('party: the stage at ${m.name}', e);
    }
  }

  void _tell() {
    if (!_gone) notifyListeners();
  }

  /// The party is over: whatever plays stops.
  Future<void> end() async {
    _run++;
    _advance?.cancel();
    rules.cancelSong();
    await _teardown();
  }

  @override
  void dispose() {
    _gone = true;
    _revealTimer?.cancel();
    _cheerTimer?.cancel();
    _advance?.cancel();
    unawaited(_cheerSound?.dispose());
    unawaited(_scoreSound?.dispose());
    unawaited(_unsaid?.cancel());
    final v = _video;
    _video = null;
    if (v != null) {
      rules.cancelSong();
      unawaited(v.close());
    }
    final s = _session;
    if (s != null) {
      rules.cancelSong();
      unawaited(s.engine.stop().catchError((_) {}));
      s.dispose();
    }
    onNow?.call(null);
    for (final n in <ChangeNotifier>[now, position, count, announcing]) {
      n.dispose();
    }
    super.dispose();
  }

  /// The song being sung on [tv] (which is gone, or let go) goes on from this phone, from where it was.
  Future<void> carryOnFrom(KaraokeEngine tv) async {
    // An MP3 plays on from this phone's own file (not as a video).
    if (_video case final TvAudio v when identical(v.tv, tv) && !_finishing) {
      final at = v.position, paused = !v.playing;
      unawaited(v.close());
      return _playVideo((makeAudio ?? PhoneAudio.new)(v.id, v.file)..even = v.even, at: at, paused: paused);
    }
    if (_video case final TvVideo v when identical(v.tv, tv) && !_finishing) {
      final at = v.position, paused = !v.playing;
      unawaited(v.close());
      return _playVideo(_makeVideo(v.id), at: at, paused: paused);
    }
    final old = _session;
    // One still being got ready finds out by itself (see [_begin]); one that has ended needs nothing.
    if (old == null || !identical(old.engine, tv) || old.loading || _finishing) return;
    await _carryOn(old);
  }

  /// A TV was taken while a song plays on this phone: the song goes on there from where it is (the other way round from
  /// [carryOnFrom]). One still being got ready starts there by itself only if it had not begun; it then stays here.
  Future<void> carryOnTo(TvKaraokeEngine tv) async {
    if (_finishing || _gone) return;
    final title = now.value?.title ?? '';
    if (_video case final v? when v is! TvVideo) {
      final at = v.position, paused = !v.playing;
      unawaited(v.close());
      // An MP3 goes to the TV as an MP3: its file (the TV's own copy or sent from here) with its words.
      if (v.isMp3 && _mp3File != null) {
        return _playVideo(
            TvAudio(v.id, tv, title: title, artist: _song?.artist ?? '', file: _mp3File!, lines: _mp3Lines())..even = v.even,
            at: at,
            paused: paused);
      }
      return _playVideo(TvVideo(v.id, tv, title: title), at: at, paused: paused);
    }
    final old = _session;
    if (old == null || old.loading || old.engine is TvKaraokeEngine) return;
    final run = _run;
    final paused = !old.playing && old.error == null;
    final session = KaraokeSession(engine: tv, file: old.file, melody: old.melodyLevel)
      ..limit = rules.volumeLimit
      ..melodyChannels = old.melodyChannels
      ..key = old.key
      ..tempo = old.tempo;
    _follow(session);
    _session = session;
    final at = old.tick;
    old.dispose();
    // The phone stops: the TV takes the song from here.
    unawaited(old.engine.stop().catchError((_) {}));
    tv.song = (title: title, artist: _song?.artist ?? '');
    tv.duet = _duet;
    _tell();
    try {
      await session.start(await store.choice(), fromTick: at);
      if (_gone || run != _run || !identical(_session, session)) return;
      if (session.error != null) {
        // The TV could not take it: it goes on here, from where it was.
        session.tick = at;
        await _carryOn(session);
        return;
      }
      if (paused) await session.togglePlay();
    } catch (e) {
      logProblem('party: going on on the TV', e);
    }
    _tell();
  }

  Future<void> _carryOn(KaraokeSession old) async {
    final run = _run;
    final paused = !old.playing && old.error == null;
    final session = KaraokeSession(engine: phone, file: old.file, melody: old.melodyLevel)
      ..melodyChannels = old.melodyChannels
      ..key = old.key
      ..tempo = old.tempo;
    _follow(session);
    _session = session;
    final at = old.tick;
    old.dispose();
    try {
      await session.start(await store.choice(), fromTick: at);
      if (paused && !_gone && run == _run && identical(_session, session)) await session.togglePlay();
    } catch (e) {
      logProblem('party: going on from the phone', e);
      // It could not go on here either: Stop moves on to the next song.
    }
    _tell();
  }

  /// Counts the songs started and stopped: one that is still being got ready when this moves on gives up.
  int _run = 0;

  /// Nothing is being sung and a song is waiting (it was just reserved): it plays at once.
  /// A queue brought back from the last party waits for the host (Start the queue) instead of starting by itself: the TV may need
  /// to be linked again first. Any song started by hand lets it go.
  bool held = false;

  /// Start the queue: the songs that wait start, the next one now.
  void release() {
    held = false;
    _tell();
    autoStart();
  }

  void autoStart() {
    if (held || _song != null || _starting || _result != null) return;
    final waiting = reservations.next;
    if (waiting != null) unawaited(start(waiting));
  }

  /// Stop ends the song being sung (no score) and the next reserved one starts; with none waiting the select screen comes back.
  Future<void> stop() async {
    _advance?.cancel();
    if (_session == null && _video == null && _pending == null && _result == null && !_starting) return;
    // Waiting for the score: it shows now. On the score card it just goes on.
    if (_pending != null) return _reveal(_pending);
    if (_result != null) return next();
    final run = ++_run;
    _starting = false;
    rules.cancelSong();
    await _teardown();
    // Another song was started meanwhile, or the party was left: what waits stays waiting.
    if (_gone || run != _run) return;
    _result = null;
    _song = null;
    _loading = false;
    _lines = const [];
    _tell();
    now.value = null;
    onNow?.call(null);
    autoStart();
  }

  Future<void> _teardown() async {
    _revealTimer?.cancel();
    _pending = null;
    _moment(PartyMoment.ended);
    if (!_gone) {
      count.value = 0;
      instrumental.value = null;
      pause.value = null;
      getReady.value = null;
      announcing.value = null;
    }
    final v = _video;
    _video = null;
    if (v != null) unawaited(v.close());
    final s = _session;
    _session = null;
    if (s == null) return;
    // Gone first, so a song still being got ready does not start after it was stopped. It is stopped where it plays: a TV may
    // have been connected since.
    s.dispose();
    try {
      await s.engine.stop();
    } catch (e) {
      logProblem('party: stopping a song', e);
    }
  }

  /// Sings the song at [path] now (the one being sung stops).
  Future<void> start(String path) async {
    held = false;
    final run = ++_run;
    _starting = true;
    try {
      await _begin(path, run);
    } finally {
      if (run == _run) _starting = false;
    }
    // A song that could not be opened leaves the stage empty: the next one waiting is tried.
    if (!_gone && run == _run && _song == null) autoStart();
  }

  Future<void> _begin(String path, int run) async {
    _advance?.cancel();
    _revealTimer?.cancel();
    _pending = null;
    final reserved = reservations.items.contains(path);
    final by = reserved
        ? (reservations.singerOf(path) ?? rules.hostName)
        : rules.hostName;
    final partner = reserved ? reservations.partnerOf(path) : null;
    // With or without the guide melody, as the singer chose when reserving (else as the setting says).
    final chosenMelody = reserved ? reservations.melodyOf(path) : null;
    // Who is shown and announced: both, in a duet.
    final who = partner == null ? by : duetName(by, partner);
    reservations.forget(path);
    if (_session != null || _video != null) rules.cancelSong();
    await _teardown();
    if (_gone || run != _run) return;
    _skippedMs = 0;
    _lastMs = 0;
    _recent
      ..remove(path)
      ..insert(0, path);
    if (_recent.length > 20) _recent.removeLast();
    final song = byPath[path] ?? (isPartyMp3(path) ? mp3?.known(path) : null);
    // (A file reserved from a folder, not one of the party's songs: its name, as the lists show it.)
    final title = song?.title ?? songNameOf(path);
    _song = song ?? PartySong(number: customNumberOf(path) ?? 0, title: title, artist: '', path: path);
    _result = null;
    _error = null;
    _loading = true;
    _finishing = false;
    _fading = false;
    _lines = const [];
    _moment(PartyMoment.opening);
    _tell();
    position.value = 0;
    try {
      _duet = null;
      if (ytIdOf(path) case final id?) return await _beginVideo(id, path, title, by, partner, song?.artist ?? '', run);
      if (isPartyMp3(path)) return await _beginMp3(path, _song!, by, partner, run);
      final bytes = await readSongBytes(path);
      final file = MidiFile.parse(
        Uint8List.fromList(bytes),
        fallbackTitle: title,
      );
      if (_gone || run != _run) return;
      // (On: at the level the party says, as songs that start with it. Asked here, not before the song leaves the queue: a
      // wait there let the same song be turned away as reserved already.)
      final wantMelody = switch (chosenMelody) {
        true => rules.melodyOnLevel,
        false => 0,
        null => await melodyAtStart() ? rules.melodyOnLevel : 0,
      };
      if (_gone || run != _run) return;
      final session = KaraokeSession(engine: tv() ?? phone, file: file, melody: wantMelody, song: path)..limit = rules.volumeLimit;
      // Where this song (or this singer) was left, in key and speed.
      await LyricLook.nextSong();
      final mem = await KeyMemory.recall(rules.keyMemory, song: path, singer: by);
      if (_gone || run != _run) return;
      if (mem != null) {
        session.key = mem.key;
        session.tempo = mem.tempo.clamp(KaraokeSession.tempoLow, KaraokeSession.tempoHigh);
      }
      _lines = [
        for (final l in file.lines)
          StageLine([
            for (final w in l.words)
              StageWord((file.secondsAt(w.tick) * 1000).round(), w.text),
          ]),
      ];
      if (partner != null) {
        _duet = duetJson(one: by, two: partner, turns: rules.duetTurns);
        _lines = duetLinesFrom(_lines, _duet);
      }
      _breaksFor = 0;
      _follow(session);
      _session = session;
      rules.startSong(title: title, singer: by, partner: partner);
      _moment(PartyMoment.opened);
      now.value = (title: title, singer: who);
      onNow?.call(path);
      _tell();
      final choice = await store.choice();
      if (rules.announce) {
        announcing.value = (singer: who, title: title, artist: song?.artist ?? '');
        if (rules.announceSpeak) _announce(partyText('say_next_up', {'singer': who, 'title': title}));
        await Future<void>.delayed(announceFor);
        if (_gone || !identical(_session, session)) return;
        await _voiceQuiet();
        if (_gone || !identical(_session, session)) return;
        announcing.value = null;
      }
      if (rules.countdown) {
        // Counting to the first word, only what does not fit in the song's own intro comes before the music (the dots count to
        // it on the rows, so nothing comes before the music then).
        final intro = _countsToWords ? firstWordMs! / session.tempo : 0;
        final before = _countsToWords && rules.countStyle == CountStyle.dots ? 0 : 3 - (intro ~/ 1000).clamp(0, 3);
        for (var n = 3; n > 3 - before; n--) {
          if (_gone || !identical(_session, session)) return;
          count.value = n;
          await Future<void>.delayed(const Duration(seconds: 1));
        }
        if (before == 3) count.value = 0; // else the song goes on with the next number
        if (_gone || !identical(_session, session)) return;
      }
      // Left, or another song taken, while this one was got ready: it does not start (nothing would show it or stop it).
      if (_gone || !identical(_session, session)) return;
      final sound = session.engine;
      if (sound is TvKaraokeEngine) {
        sound.song = (title: title, artist: song?.artist ?? '');
        sound.duet = _duet;
      }
      await session.start(choice);
      if (_gone) {
        // The party was left while the song was starting: it stops with it.
        unawaited(session.engine.stop().catchError((_) {}));
        return;
      }
      if (!identical(_session, session)) return;
      // The TV went away while the song was being got ready.
      if (sound is TvKaraokeEngine && sound.isLost && session.error != null) {
        await _carryOn(session);
      } else if (session.error case final why?) {
        // It could not start (the TV gave up waiting for its sounds, say): not left on the screen as if it were being sung, with
        // the count stopped on a number.
        if (run != _run) return;
        _error = why;
        // The sound failed, not the song: the party waits (the next songs would fail the same way, and be lost), and a reserved
        // song goes back to the top of the list for another try.
        held = true;
        if (reserved) {
          reservations.reserveFirst(path, by: reservations.singerOf(path) ?? by);
          if (partner != null) reservations.setPartner(path, partner);
        }
        await _failed();
        return;
      }
      if (_gone || run != _run) return;
      _moment(PartyMoment.singing);
    } on MidiFormatException catch (e) {
      if (run != _run) return;
      _error = e.message;
      await _failed();
    } catch (e) {
      logProblem('party: opening a song', e);
      if (run != _run) return;
      _error = 'That song could not be opened.';
      await _failed();
    }
    if (!_gone && run == _run) {
      _loading = false;
      _tell();
      if (_session case final s?) {
        tv()?.tellKey(s.key);
        tv()?.tellMelody(s.hasMelody ? s.melodyLevel : null);
      }
    }
  }

  PartyVideo _makeVideo(String id) => (makeVideo ?? PhoneVideo.new)(id);

  /// An MP3: it plays with the stage's background and its timed words, and none of the karaoke things: it is not a song
  /// that is sung (no score, no 3-2-1, no timer, no melody, no key, not in what was sung).
  /// The file of the MP3 playing (for it to move between this phone and the TV).
  String? _mp3File;

  /// The MP3's timed words as the TV takes them: when each line starts, and its text.
  List<(int, String)> _mp3Lines() => [
        for (final l in _lines)
          if (l.words.isNotEmpty) (l.words.first.ms, l.words.map((w) => w.text).join()),
      ];

  Future<void> _beginMp3(String path, PartySong song, String by, String? partner, int run) async {
    final play = mp3;
    final file = await play?.fileOf(path);
    if (_gone || run != _run) return;
    if (play == null || file == null) {
      _error = 'That MP3 is not here any more.';
      await _failed();
      if (!_gone && run == _run) {
        _loading = false;
        _tell();
      }
      return;
    }
    _lines = await play.wordsOf(song, file);
    if (_gone || run != _run) return;
    if (!await _opening(path, song.title, by, partner, song.artist, run, scored: false)) return;
    // A loud MP3 is brought down to the usual loudness (measured while it waited; see PartyMp3Play.evenOf).
    final even = await play.evenOf(path);
    if (_gone || run != _run) return;
    final on = tv();
    _mp3File = file;
    await _playVideo((on == null
        ? (makeAudio ?? PhoneAudio.new)(path, file)
        : TvAudio(path, on, title: song.title, artist: song.artist, file: file, lines: _mp3Lines()))
      ..even = even);
    if (_gone || run != _run) return;
    _moment(PartyMoment.singing);
  }

  /// A YouTube song: the video brings its own words, so there is no 3-2-1, no key and nothing behind it.
  Future<void> _beginVideo(String id, String path, String title, String by, String? partner, String artist, int run) async {
    if (!await _opening(path, title, by, partner, artist, run)) return;
    final on = tv();
    await _playVideo(on == null ? _makeVideo(id) : TvVideo(id, on, title: title));
    if (_gone || run != _run) return;
    _moment(PartyMoment.singing);
  }

  /// What a video or an MP3 does as it opens: who sings it, and "Next up" said when the party says so ([scored]: a song
  /// that is sung and scored). False: another song was asked for meanwhile.
  Future<bool> _opening(String path, String title, String by, String? partner, String artist, int run, {bool scored = true}) async {
    final who = partner == null ? by : duetName(by, partner);
    if (scored) rules.startSong(title: title, singer: by, partner: partner);
    _moment(PartyMoment.opened);
    now.value = (title: title, singer: who);
    onNow?.call(path);
    _tell();
    if (rules.announce) {
      announcing.value = (singer: who, title: title, artist: artist);
      if (rules.announceSpeak) _announce(partyText('say_next_up', {'singer': who, 'title': title}));
      await Future<void>.delayed(announceFor);
      if (_gone || run != _run) return false;
      await _voiceQuiet();
      if (_gone || run != _run) return false;
      announcing.value = null;
    }
    return true;
  }

  Future<void> _playVideo(PartyVideo v, {int at = 0, bool paused = false}) async {
    _video = v;
    v.limit = rules.volumeLimit * v.even;
    // On the TV there is nothing to wait for here.
    _loading = v.view != null;
    var was = v.playing;
    v.addListener(() {
      if (_gone || !identical(_video, v)) return;
      if (v.problem case final problem?) {
        if (v.never) onVideo?.call(v.id, bad: true);
        say(problem);
        unawaited(stop());
        return;
      }
      if (v is TvVideo && v.stopped) {
        unawaited(stop());
        return;
      }
      if (v.ended) {
        onVideo?.call(v.id, bad: false);
        // At once: the player would show other videos now.
        _video = null;
        unawaited(v.close());
        _finish();
        _tell();
        return;
      }
      position.value = v.positionMs;
      // Quiet hours start (or end) during a song: the sound follows.
      if (v.limit != rules.volumeLimit * v.even) unawaited(v.setLimit(rules.volumeLimit * v.even));
      if ((_loading && v.started) || was != v.playing) {
        was = v.playing;
        if (v.started) _loading = false;
        _tell();
      }
    });
    _tell();
    await v.start(at: at, paused: paused);
  }

  /// An MP3 with no timed words: its name stays in the middle all through (on the TV too), so the screen is not empty.
  bool get nameStays => _song != null && (_video?.isMp3 ?? false) && _lines.isEmpty;

  /// When the first word is sung, in ms of the song (null: no words).
  int? get firstWordMs => _lines.firstOrNull?.startMs;

  /// How long the song's title card stays in the middle as it starts (ms of the song; 0: none), as a karaoke machine shows it
  /// over the intro. Not when "Next up" has just said it; gone by the time the first lines come in (4 s before they are sung).
  int get introMs {
    if (nameStays) return 1 << 30;
    if (rules.announce || _song == null) return 0;
    final first = firstWordMs;
    final ms = first == null ? 8000 : min(8000, first - lyricComeBackMs);
    return ms < 1500 ? 0 : ms;
  }

  /// What the title card says: the song's number (as the songbook shows it; empty for a song without one), its name, the
  /// artist and who sings it.
  ({String number, String title, String artist, String singer})? get titleCard {
    final s = _song;
    if (s == null) return null;
    return (number: s.number > 0 ? shownNumber(s.number, machine: rules.machineNumbers) : '', title: s.title, artist: s.artist, singer: rules.shownNow ?? '');
  }

  /// When the last word of the song being sung is sung, in ms of the song (null: a song with no words, e.g. from YouTube).
  int? get lastWordMs => _lines.lastWhere((l) => l.words.isNotEmpty, orElse: () => const StageLine([])).words.lastOrNull?.ms;

  /// The 3-2-1 goes on over the music. A song whose words come at once is counted in before it.
  bool get _countsToWords => rules.countdown && rules.countToWords && (firstWordMs ?? 0) >= 1000;

  /// The countdown dots by the words' rows (instead of the 3-2-1 to the words): at the first word, and after the breaks.
  ({bool start, bool breaks}) get wordDots {
    final on = rules.countdown && rules.countStyle == CountStyle.dots;
    return (start: on && rules.countToWords, breaks: on && rules.countBreaks);
  }

  /// The last three seconds before the first word, and before the words come back after a long break.
  void _countIn(KaraokeSession session, int at) {
    if (!session.playing) return;
    var n = 0;
    // The dots count on the words' rows themselves.
    if (rules.countdown && rules.countStyle == CountStyle.numbers) {
      for (final word in [if (_countsToWords) firstWordMs!, if (rules.countBreaks) ..._wordsAfterBreaks()]) {
        final left = (word - at) / session.tempo;
        if (left > 0 && left <= 3000) n = (left / 1000).ceil();
      }
    }
    if (count.value != n) count.value = n;
    _musicLeft(session, at, n);
  }

  /// The break in the singing the words' rows start afresh after: the break card's when it comes sooner than the rows' own, so
  /// a line sung after a break is not shown before the card hides it.
  int get wordsBreakMs => rules.breakCard ? min(lyricBreakMs, rules.breakSeconds * 1000) : lyricBreakMs;

  /// The ring in the corner while only music plays (the 3-2-1, or the dots, take over from it).
  void _musicLeft(KaraokeSession session, int at, int counting) {
    ({int left, int of})? ring;
    PartyPause? card;
    if ((rules.instrumentalTimer || rules.breakCard) && counting == 0) {
      final ms = rules.breakSeconds * 1000;
      if (_stretchesFor != ms || !identical(_stretchesOf, _lines)) {
        _stretchesFor = ms;
        _stretchesOf = _lines;
        _stretches = musicStretches(_lines, ms);
      }
      for (final (from, to) in _stretches) {
        if (at >= from && at < to) {
          final leftMs = (to - at) / session.tempo;
          // The dots before the words take over from it, as the 3-2-1 does.
          final dots = wordDots;
          final dotted = leftMs <= lyricDots * 1000 && (from == 0 ? dots.start : dots.breaks);
          if (rules.instrumentalTimer && !dotted) ring = (left: (leftMs / 1000).ceil(), of: ((to - from) / session.tempo / 1000).ceil());
          // Gone a few seconds before the words, so the singer looks at them again.
          if (rules.breakCard && from > 0 && leftMs > 4000) card = _pauseCard();
          break;
        }
      }
    }
    if (instrumental.value != ring) instrumental.value = ring;
    if (pause.value != card) pause.value = card;
  }

  /// The next singer is called [PartyRules.getReadySeconds] before the song ends ([endMs], ms of the song), once aloud.
  void _callNext(KaraokeSession session, int at, int? endMs) {
    ({String singer, String title})? call;
    final waiting = reservations.items;
    if (rules.getReady && endMs != null && waiting.isNotEmpty) {
      final left = (endMs - at) / session.tempo;
      if (left > 0 && left <= rules.getReadySeconds * 1000) {
        final p = waiting.first;
        final who = reservations.whoOf(p, rules.hostName);
        // The same singer again is not told to get ready: they are there.
        if (who != now.value?.singer) call = (singer: who, title: byPath[p]?.title ?? songNameOf(p));
      }
    }
    if (getReady.value != call) getReady.value = call;
    final song = _song?.path;
    if (call != null && song != null && _calledFor != song) {
      _calledFor = song;
      if (rules.announceSpeak) _announce(partyText('say_get_ready', {'singer': call.singer}));
    }
  }

  PartyPause? _pauseCard() {
    final s = _song, who = now.value;
    if (s == null) return null;
    final waiting = reservations.items;
    String? next;
    if (waiting.isNotEmpty) {
      final p = waiting.first;
      final title = byPath[p]?.title ?? songNameOf(p);
      final by = reservations.singerOf(p) == null && reservations.partnerOf(p) == null ? null : reservations.whoOf(p, rules.hostName);
      next = by == null ? title : '$by  –  $title';
    }
    return PartyPause(title: s.title, artist: s.artist, singer: who?.singer ?? '', next: next);
  }

  /// The stage follows [session]: where the song is, and when it has ended.
  void _follow(KaraokeSession session) {
    session.addListener(() {
      if (_gone || !identical(_session, session)) return;
      final at = (session.file.secondsAt(session.tick) * 1000).round();
      if (at - _lastMs > 2500 && _lastMs > 0) _skippedMs += at - _lastMs;
      _lastMs = at;
      position.value = at;
      _countIn(session, at);
      // Quiet hours start (or end) during a song: the sound follows.
      if (!_fading) {
        final quiet = rules.volumeLimit;
        if (session.limit != quiet) unawaited(session.applyLimit(quiet));
      }
      if (session.done && !_finishing) {
        _finish();
      } else if (!_finishing && !_fading && session.playing) {
        final file = session.file;
        final end = songEnd(
          lastWordMs: _lines.lastOrNull?.words.lastOrNull?.ms,
          lastNoteMs: (file.secondsAt(file.lastNoteTick) * 1000).round(),
          afterWords: rules.endAfterWords,
        );
        _callNext(session, at, end?.ms);
        if (end != null && at > end.ms) {
          if (end.fade) {
            unawaited(_fadeOut(session));
          } else {
            _finish();
            unawaited(session.stop());
          }
        }
      }
    });
  }

  /// The music goes down softly, then the song is over. A song that is paused or left meanwhile is not.
  Future<void> _fadeOut(KaraokeSession session) async {
    _fading = true;
    final full = KaraokeSession.gainOf(session.volume) * session.limit;
    for (var i = 9; i >= 0; i--) {
      await Future<void>.delayed(const Duration(milliseconds: 150));
      if (_gone || _finishing || !identical(_session, session)) return;
      try {
        if (!session.playing) {
          await session.engine.setGain(full);
          _fading = false;
          return;
        }
        await session.engine.setGain(full * i / 10);
      } catch (_) {/* it ends without the fade */}
    }
    if (_gone || _finishing || !identical(_session, session)) return;
    _finish();
    await session.stop();
  }

  Future<void> _failed() async {
    final run = _run;
    rules.cancelSong();
    await _teardown();
    if (run != _run) return;
    if (!_gone) now.value = null;
    onNow?.call(null);
    if (!_gone) {
      _song = null;
      _tell();
      say(_error ?? partyText('msg_could_not_play'));
    }
  }

  /// The song ended: it is scored, then the next one follows.
  void _finish() {
    _finishing = true;
    _moment(PartyMoment.ended);
    final sung = _lines.isEmpty || _lines.last.words.isEmpty ? 0 : _lines.last.words.last.ms;
    final stay = sung <= 0 ? 1.0 : (1 - _skippedMs / sung).clamp(0.0, 1.0);
    final singer = rules.singerNow;
    var result = rules.finishSong(stay: stay);
    if ((_song, result) case (final s?, final r?)) {
      result = r.withBadge(history.badgeFor(path: s.path, singer: r.singer, score: r.score, votes: r.votes, votedOnly: rules.topVotedOnly));
    }
    if (_song case final s? when singer != null) {
      unawaited(history.add(path: s.path, title: s.title, artist: s.artist, singer: singer, score: result?.score, votes: result?.votes ?? 0));
    }
    if (!_gone) now.value = null;
    onNow?.call(null);
    // The score card comes a moment after the song ends (the setting), so the last words can be taken in.
    if (result == null || rules.scoreDelay == 0) {
      _reveal(result);
    } else {
      _pending = result;
      _revealTimer?.cancel();
      _revealTimer = Timer(Duration(seconds: rules.scoreDelay), () => _reveal(result));
    }
  }

  /// The TV, when the voice and the sounds are to come from it.
  TvKaraokeEngine? get _tvSounds {
    final t = tv();
    return rules.tvSounds && t != null && t.makesSounds ? t : null;
  }

  /// Says it on the TV, or here.
  void _announce(String text) {
    final here = speak ?? sayAloud;
    final t = _tvSounds;
    if (t == null) return unawaited(here(text));
    // A TV without a voice says so: then it is said here.
    unawaited(_unsaid?.cancel());
    _unsaid = t.unsaid.listen((x) {
      if (!_gone && x == text) unawaited(here(x));
    });
    t.say(text);
  }

  StreamSubscription<String>? _unsaid;

  void _sound(ScoreSound sound, Future<void> Function()? own) {
    final t = _tvSounds;
    if (t == null) return unawaited((own ?? sound.play)());
    unawaited(sound.path().then((path) async {
      if (path != null && !_gone && _result != null) await t.playSound(path);
    }));
  }

  /// The score card shows (with its sound), and the wait for the next song starts.
  void _reveal(SongResult? result) {
    _revealTimer?.cancel();
    _pending = null;
    if (_gone) return;
    _result = result;
    _moment(PartyMoment.score);
    _tell();
    if (result != null) _sound(_scoreSound ??= ScoreSound(), playScore);
    _cheerTimer?.cancel();
    // Once the number stands, the sound of its level: a fanfare, applause, a clap or a try-again (as on a karaoke machine).
    if (result != null) {
      final cheer = _cheerSound ??= ScoreSound();
      cheer.pick = () => cheerPathFor(result.score);
      final own = playCheer;
      // (Once the number has counted up: [cheerAfter] is for the quick count, the party may count slower.)
      _cheerTimer = Timer(cheerAfter * (scoreCountMs / 2400), () => _sound(cheer, own == null ? null : () => own(result.score)));
    }
    _advance?.cancel();
    _advance = Timer(
      result == null ? (holdUnscored?.call() ?? const Duration(milliseconds: 1500)) : _scoreHold(result),
      next,
    );
  }

  /// How long the score card stays: as long as asked, and at least until the number has counted up and been seen a moment (a
  /// slow count is not cut off by the next song).
  Duration _scoreHold(SongResult r) {
    final least = Duration(milliseconds: scoreCountMs + 1000);
    return least > afterScore ? least : afterScore;
  }

  /// The score has been seen: the next song starts, or the stage is empty.
  Future<void> next() async {
    if (_gone) return;
    _advance?.cancel();
    _cheerTimer?.cancel();
    unawaited(_findHit());
    unawaited(_scoreSound?.stop());
    unawaited(_cheerSound?.stop());
    if (_tvSounds case final t?) t.hush();
    final waiting = reservations.next;
    if (waiting != null) {
      await start(waiting);
      return;
    }
    final run = _run;
    await _teardown();
    // A song started while the last one was stopping (a number played on the score card) is not forgotten: it is the one sung.
    if (_gone || run != _run) return;
    _result = null;
    _song = null;
    _lines = const [];
    _tell();
    // One reserved meanwhile starts, as it would on an empty stage.
    autoStart();
  }

  /// How loud the guide melody of the song being sung is (0 to 100 %), or null (no song, or none with a melody found).
  int? get melody {
    final s = _session;
    return s == null || s.loading || s.error != null || !s.hasMelody ? null : s.melodyLevel;
  }

  /// How loud the guide melody of the song being sung is to be (0 to 100 %; it goes on from where it is).
  Future<void> setMelody(int level) async {
    final s = _session;
    if (s == null || s.loading || !s.hasMelody) return;
    await s.setMelodyLevel(level);
    tv()?.tellMelody(s.melodyLevel);
    _tell();
  }

  /// The MELODY key: off and on (at the level the party says), or one step louder each time (0, 25, 50, 75, 100 % and round).
  Future<void> nextMelody() async {
    if (melody case final level?) await setMelody(rules.melodyOn == 0 ? nextMelodyLevel(level) : (level > 0 ? 0 : rules.melodyOn));
  }

  /// The instruments that are the melody of the song being sung, chosen by hand; kept for that song (null: back to the guess).
  Future<void> chooseMelody(Set<int>? channels) async {
    final s = _session, song = _song;
    if (s == null || song == null) return;
    await MelodyMemory.save(song.path, channels);
    await s.setMelodyChannels(channels ?? s.file.melody.channels);
    tv()?.tellMelody(s.hasMelody ? s.melodyLevel : null);
    _tell();
  }

  Future<void> key(int delta) async {
    final s = _session;
    if (s != null && !s.loading) {
      await s.setKey(s.key + delta);
      tv()?.tellKey(s.key);
      _rememberKey(s);
    }
  }

  /// The key and speed of the song being sung are kept for next time (as the setting says).
  void _rememberKey(KaraokeSession s) {
    final song = _song;
    if (song == null) return;
    unawaited(KeyMemory.save(rules.keyMemory, song: song.path, singer: rules.singerNow ?? rules.hostName, key: s.key, tempo: s.tempo));
  }

  Future<void> tempo(int delta) async {
    final s = _session;
    if (s == null || s.loading) return;
    final steps = ((s.tempo - 1) / 0.05).round() + delta;
    await s.setTempo(
      (1 + steps * 0.05).clamp(
        KaraokeSession.tempoLow,
        KaraokeSession.tempoHigh,
      ),
    );
    _rememberKey(s);
  }
}

/// What shows in a long break in the singing: the song, who sings it and who is next (null: nobody waits).
@immutable
class PartyPause {
  const PartyPause({required this.title, required this.artist, required this.singer, this.next});

  final String title, artist, singer;
  final String? next;

  Map<String, Object?> toJson() => {'title': title, 'artist': artist, 'singer': singer, if (next != null) 'next': next};

  @override
  bool operator ==(Object other) => other is PartyPause && other.title == title && other.artist == artist && other.singer == singer && other.next == next;

  @override
  int get hashCode => Object.hash(title, artist, singer, next);
}
