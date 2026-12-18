/// The rules of a karaoke party: who may reserve a song, who goes next, and the score a song gets. No screens in here.
///
/// Queue: *fair* (everyone gets a turn before anyone sings again: the singer who has sung fewest goes first) or *normal*
/// (strictly in the order asked). A singer can have only so many songs waiting (the reservation limit) and may have to wait
/// a while after singing (the cooldown). Scores: the guests who are not singing give 0 to 100; the score is their average.
library;

import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'duet.dart';
import 'karaoke_reservations.dart';
import 'last_queue.dart' show LastQueueMode;
import 'party_suggest.dart' show IdleKind;

enum QueueMode { fair, normal }

/// How generous the app is when it makes up the score.
/// Which YouTube songs of a party go into the list kept for the next one.
enum YoutubeKeep { sung, reserved, none }

enum ScoreLevel { easy, normal, hard }

/// How the count to the words looks: a karaoke machine's dots by the first line (one goes out each second), or our big 3-2-1.
enum CountStyle {
  dots('Dots'),
  numbers('3-2-1');

  const CountStyle(this.label);
  final String label;
}

/// How the score comes: the digits spin and stop one by one, as on a karaoke machine, or the number counts up from 00.
enum ScoreStyle {
  rolling('Rolling digits'),
  countUp('Count up');

  const ScoreStyle(this.label);
  final String label;
}

/// How the instrumental timer looks: in the words' colour, outlined like the dots and the party's numbers, or the cyan ring on
/// a dark disc (as before).
enum RingStyle {
  stage('Stage'),
  classic('Classic');

  const RingStyle(this.label);
  final String label;
}

/// What the stage remembers of the key and the speed of a song: nothing, per song (whoever sings it) or per singer (whatever they sing).
enum KeyMemoryMode { off, song, singer }

/// How the stage's top line shows how many songs are reserved: an outlined pink R and the count, like the rest of the line
/// (none while nothing waits), or the karaoke machine's blue box with the white R (always there).
enum ReservedLook { outline, box }

/// What a singer has done in this party.
class SingerStats {
  SingerStats(this.name);

  final String name;
  int sung = 0;
  DateTime? lastSang;
  final List<int> scores = [];
}

/// The score a song was given.
class SongResult {
  const SongResult({required this.singer, required this.title, required this.score, required this.votes, this.badge});

  final String singer;
  final String title;
  final int score;

  /// How many guests gave a score (0: the score was worked out by the app).
  final int votes;

  /// "NEW BEST!" and the like (null: nothing special).
  final String? badge;

  SongResult withBadge(String? badge) => SongResult(singer: singer, title: title, score: score, votes: votes, badge: badge);

  bool get auto => votes == 0;
  ScoreTier get tier => tierOf(score);
}

class ScoreTier {
  const ScoreTier(this.title, this.line);
  final String title;
  final String line;
}

/// A good score (NICE ONE and up): confetti falls and the cheer plays.
const goodScoreFrom = 70;

/// PERFECT, AMAZING, GREAT JOB, NICE ONE, GOOD TRY, KEEP SINGING.
ScoreTier tierOf(int score) {
  if (score >= 95) return const ScoreTier('PERFECT', 'A flawless performance');
  if (score >= 90) return const ScoreTier('AMAZING', 'Absolutely outstanding');
  if (score >= 80) return const ScoreTier('GREAT JOB', 'Powerful and confident');
  if (score >= 70) return const ScoreTier('NICE ONE', 'A solid performance');
  if (score >= 60) return const ScoreTier('GOOD TRY', 'You are getting there');
  return const ScoreTier('KEEP SINGING', 'Practice makes perfect');
}

class PartyRules extends ChangeNotifier {
  PartyRules({required this.reservations, DateTime Function()? now, Random? random, this.nameDefault = partyDefault})
      : _now = now ?? DateTime.now,
        _random = random ?? Random(),
        partyName = nameDefault {
    reservations.setFair(true, sungBy: _sungBy);
  }

  final KaraokeReservations reservations;
  final DateTime Function() _now;
  final Random _random;

  static const hostDefault = 'Host';

  /// The name the host's songs go under ("Singing as ...").
  String hostName = hostDefault;

  static const partyDefault = 'Karaoke';

  /// What the party is called when not named (a TV's own party has its own: see tv_party.dart).
  final String nameDefault;

  /// What the party is called, at the top of the guests' page and of the invitation.
  String partyName;

  QueueMode _mode = QueueMode.fair;
  QueueMode get mode => _mode;

  /// Songs one singer can have waiting at once (-1: no limit).
  int limit = 3;

  /// Seconds a singer waits after singing before reserving again (0: none).
  int cooldown = 0;

  /// A singer cannot reserve a song they already have waiting.
  bool preventDuplicates = true;

  /// The host may put a song first (FIRST).
  bool allowFirst = true;
  bool scoring = true;

  /// A score is worked out by the app when no guest gave one.
  bool autoScore = true;

  ScoreLevel scoreLevel = ScoreLevel.normal;

  /// No new guests (not kept: the next party is open again).
  bool locked = false;

  /// Guests can take their own waiting songs out.
  bool guestsRemove = true;

  /// The guest who sings can stop the song.
  bool guestsStop = true;

  /// The guest who sings can turn the guide melody on or off: on their phone while they sing, and when they reserve.
  bool singerMelody = true;

  /// The guest who sings can make their own song higher or lower and faster or slower, on their phone, a little way only
  /// ([PartyServer.singerKeyLimit], [PartyServer.singerTempoLimit]).
  bool singerTune = true;

  /// The songs guests saved are kept here too, to give back when their own phone does not have them.
  bool keepSaved = true;

  /// Guests can share lists with each other, and give them to the host.
  bool shareLists = true;

  /// The guests' address carries a party code (`?r=ABC-1234`): only those given the link get in. Without it the address is
  /// only the phone's, short enough to type, and the same at every party.
  bool askCode = false;

  /// The keypads take another machine's numbers (a Platinum songbook's, from `machine-numbers.csv`) instead of ours. On from a
  /// fresh install: it only counts where the numbers file is.
  bool machineNumbers = true;

  /// A queue left from a party that closed by itself: asked about, brought back at once, or let go.
  LastQueueMode lastQueue = LastQueueMode.ask;

  /// How the stage shows the number of songs reserved.
  ReservedLook reservedLook = ReservedLook.outline;

  /// The buttons on the stage hide after this many seconds without a touch (0: they stay). A tap on the screen brings them back.
  int hideButtons = 5;

  /// The times the settings step through.
  static const hideTimes = [0, 3, 5, 10, 15, 30];

  /// Each number tapped on the keypad is said aloud while nothing is playing or waiting (needs RemoteTunes/Vocal Numbers).
  bool speakNumbers = true;

  /// ... and while a song plays too.
  bool speakAlways = false;

  /// The door the guests' page opens on (the next free one is used when it is busy). Takes effect when the party starts.
  int port = 8080;
  static const ports = [8080, 8081, 8088, 8888, 9090];

  /// A 3-2-1 on the stage before each song starts.
  bool countdown = true;

  /// The 3-2-1 counts down to the first word, over the music (off: it comes before the music, and the words come after the intro).
  bool countToWords = true;

  /// ... and to the words after a long break in the song.
  bool countBreaks = true;

  /// Dots by the first line (as on a karaoke machine) or the big 3-2-1 above the words. The count before the music (when it
  /// does not count to the words) is always the 3-2-1.
  CountStyle countStyle = CountStyle.dots;

  /// A ring in the corner counts down the seconds of music before the words (at the start, and after a long break).
  bool instrumentalTimer = true;

  /// How the instrumental timer looks.
  RingStyle ringStyle = RingStyle.stage;

  /// This many seconds without a word is a long break.
  int breakSeconds = 10;

  /// In a long break in the singing the song's name, the singer and who is next show again.
  bool breakCard = true;

  /// Near the end of a song the next singer is called to get ready, [getReadySeconds] before it ends: on the stage, on the TV,
  /// aloud (with *Say it aloud*) and on that guest's own phone.
  bool getReady = true;

  /// The confetti after a good score: how many pieces (0: none), for how long (ms), and for every score, not only good ones.
  int confetti = 70;
  int confettiMs = 6000;
  bool confettiAlways = false;
  static const confettiAmounts = [0, 30, 70, 150, 300];
  static const confettiLengths = [2000, 3600, 6000, 10000, 15000];
  int getReadySeconds = 30;
  static const getReadyTimes = [15, 20, 30, 45, 60];
  static const breakTimes = [5, 8, 10, 15, 20, 30];

  /// Guests may add YouTube songs.
  bool youtube = true;
  YoutubeKeep youtubeKeep = YoutubeKeep.sung;

  /// How many seconds the music plays on after the last word before it fades out and the score comes (0: to its end). The silence
  /// that many files end with is never waited for.
  int endAfterWords = 0;
  static const endTimes = [5, 8, 12, 20, 30, 0];

  /// Seconds between the end of the song and the score card (0: at once).
  int scoreDelay = 2;
  static const scoreDelays = [0, 1, 2, 3, 5, 8];

  /// How long the score counts up from 00, in ms (on a TV the quick one was over before the room looked); [scoreWithDrum]: as
  /// long as the score sound takes to its crash, as on a karaoke machine.
  int scoreCountMs = scoreWithDrum;
  static const scoreWithDrum = 0;

  /// The digits spin and stop (as on a karaoke machine) or the number counts up.
  ScoreStyle scoreStyle = ScoreStyle.rolling;
  static const scoreCounts = [scoreWithDrum, 2400, 4000, 6000];

  /// How loud the guide melody is when it is on (a song that starts with it, a singer who wants it, the MELODY key), in %;
  /// 0: the MELODY key goes one step louder each time (25, 50, 75, 100 and off), and songs start with it at 100.
  int melodyOn = 50;
  static const melodyOns = [25, 50, 75, 100, 0];

  /// The guide melody's level when it is turned on.
  int get melodyOnLevel => melodyOn == 0 ? 100 : melodyOn;

  /// Before each song the stage shows who sings what ("Next up: Ana, Boom Boom"); [announceSpeak] also says it aloud.
  bool announce = true;

  /// The TV's own party: when it is over (Back on its recap, or the recap counted down) the app closes, for Android's home
  /// screen at once; off: back to the app's start screen. (Leaving it from the party menu goes to the start screen anyway.)
  bool closeAppAfter = true;
  bool announceSpeak = false;

  /// Quiet hours (off at first): from [quietFrom] to [quietTo] (minutes after midnight; it may go past midnight) the songs play at
  /// [quietVolume] percent of their volume and, with [quietNoSongs], guests cannot add songs (the host still can).
  bool quietOn = false;
  int quietFrom = 22 * 60;
  int quietTo = 7 * 60;
  int quietVolume = 40;
  bool quietNoSongs = true;

  /// Photo collage: the phone or tablet showing the party takes 4 pictures of the singer with its front camera during each song,
  /// and shows them together when the song ends. Off at first.
  bool photos = false;

  /// The collages are kept in RemoteTunes/Party photos (else they are gone once shown). Off at first.
  bool keepPhotos = false;

  /// Guests can play a cheer or applause from their page while someone sings (on at first); [guestBoo] adds a boo (off at first:
  /// not every singer takes it well).
  bool guestSounds = true;
  bool guestBoo = false;

  /// Guests can see the photos of earlier parties too (off at first: only this party's).
  bool guestOldPhotos = false;

  /// Text under the collage (on at first), and which of its lines: a name, the song, who sang, the date.
  bool collageText = true;
  /// (The name line is the party's name, [partyName].)
  bool collageApp = true;
  bool collageSong = true;
  bool collageSinger = true;
  bool collageDate = true;
  static const quietVolumes = [10, 20, 30, 40, 50, 60, 70, 80];

  /// [at] is in the quiet hours (whether they are on or not).
  bool quietAt(DateTime at) {
    final m = at.hour * 60 + at.minute;
    if (quietFrom == quietTo) return false;
    return quietFrom < quietTo ? m >= quietFrom && m < quietTo : m >= quietFrom || m < quietTo;
  }

  /// Quiet hours are on and it is that time now.
  bool get quietNow => quietOn && quietAt(_now());

  /// The share of their volume the songs play at now.
  double get volumeLimit => quietNow ? quietVolume / 100 : 1;

  /// "10:00 pm".
  static String clock(int minutes) {
    final h = minutes ~/ 60 % 24, m = minutes % 60;
    return '${h % 12 == 0 ? 12 : h % 12}:${m.toString().padLeft(2, '0')} ${h < 12 ? 'am' : 'pm'}';
  }

  /// How the two singers of a duet take turns (see duet.dart).
  DuetTurns duetTurns = DuetTurns.verse;

  /// With a TV, the voice and the sounds after a song come from it (off: from this phone).
  bool tvSounds = true;

  /// What is remembered about the key and the speed a song was sung at: nothing, per song, or per singer.
  KeyMemoryMode keyMemory = KeyMemoryMode.song;

  /// On the select screen, after this many seconds with nothing typed, the idle pages take turns (0: never).
  int suggestAfter = 60;
  static const suggestTimes = [0, 15, 30, 45, 60, 90, 120];

  /// How many seconds each idle page stays.
  int idlePage = 15;
  static const idlePageTimes = [5, 10, 15, 20, 30, 60];

  /// The idle pages that take turns.
  Set<IdleKind> idlePages = IdleKind.values.toSet();

  /// Only scores the guests gave count for the top scores (off: also those the app worked out).
  bool topVotedOnly = false;

  /// The background videos (RemoteTunes/BGV) take turns: a new one with each song, or after [bgvEvery] seconds.
  bool bgvRotate = false;

  /// Seconds between two backgrounds (0: a new one with each song).
  int bgvEvery = 0;

  /// The times a background can last, in seconds, as the settings step through them (0: each song).
  static const bgvTimes = [0, 30, 60, 120, 180, 300, 600];

  final Map<String, SingerStats> singers = {};

  int _sungBy(String? singer) => singers[singer ?? hostName]?.sung ?? 0;

  // ---- who is here ----

  /// Makes sure [name] is listed (a guest who joined, or a name the host typed).
  SingerStats addSinger(String name) {
    final s = singers.putIfAbsent(name, () => SingerStats(name));
    notifyListeners();
    return s;
  }

  void removeSinger(String name) {
    singers.remove(name);
    notifyListeners();
  }

  /// Everyone who can sing: the host and those who joined, with the host first.
  /// The singers who were scored, best first: by average score, then best score, then songs sung.
  List<({String name, int sung, int best, int average})> leaderboard() {
    final rows = [
      for (final s in singers.values)
        if (s.scores.isNotEmpty)
          (name: s.name, sung: s.sung, best: s.scores.reduce(max), average: (s.scores.reduce((a, b) => a + b) / s.scores.length).round()),
    ];
    rows.sort((a, b) {
      final c = b.average.compareTo(a.average);
      if (c != 0) return c;
      final d = b.best.compareTo(a.best);
      return d != 0 ? d : b.sung.compareTo(a.sung);
    });
    return rows;
  }

  List<SingerStats> get everyone {
    final host = singers.putIfAbsent(hostName, () => SingerStats(hostName));
    return [host, ...singers.values.where((s) => s.name != hostName)];
  }

  void setHostName(String name) {
    final n = name.trim();
    if (n.isEmpty) return;
    hostName = n;
    singers.putIfAbsent(n, () => SingerStats(n));
    notifyListeners();
  }

  // ---- the queue ----

  void setMode(QueueMode mode) {
    _mode = mode;
    reservations.setFair(mode == QueueMode.fair);
    notifyListeners();
    save();
  }

  /// Why [singer] cannot reserve [path] now (null: they can). The host is not held to the limit or the cooldown.
  String? reserveProblem(String singer, String path, {bool isHost = false}) {
    if (reservations.items.contains(path)) {
      return reservations.singerOf(path) == singer && preventDuplicates ? 'You have that song waiting already.' : 'Someone reserved that song already.';
    }
    if (isHost) return null;
    if (quietNoSongs && quietNow) return 'Quiet hours: no new songs until ${clock(quietTo)}.';
    if (limit >= 0 && reservations.waitingOf(singer) >= limit) {
      return limit == 0 ? 'Reservations are closed.' : 'Reservation limit reached. Sing one before reserving another.';
    }
    final last = singers[singer]?.lastSang;
    if (cooldown > 0 && last != null) {
      final wait = cooldown - _now().difference(last).inSeconds;
      if (wait > 0) return 'Wait $wait more second${wait == 1 ? '' : 's'} before reserving again.';
    }
    return null;
  }

  // ---- the song being sung and its score ----

  String? _songTitle;
  String? _singer;
  final Map<String, int> _votes = {};

  /// The phone each vote came from: one phone, one vote.
  final Map<String, String> _votePhones = {};

  /// The score of the song sung last (guests see it on their page).
  SongResult? lastResult;

  /// Who is singing now (null: nobody).
  String? get singerNow => _singer;

  /// Who sings it with [singerNow] (null: no duet), and the two as shown ("Ana & Ben").
  String? _partner;
  String? get partnerNow => _partner;
  String? get shownNow => _singer == null ? null : (_partner == null ? _singer : duetName(_singer!, _partner!));
  String? get songNow => _songTitle;

  /// A guest goes by another name now: the song they sing, and their score for it, go with them.
  void renameSinger(String from, String to) {
    if (_singer == from) _singer = to;
    if (_partner == from) _partner = to;
    final vote = _votes.remove(from);
    if (vote != null) _votes[to] = vote;
    final phone = _votePhones.remove(from);
    if (phone != null) _votePhones[to] = phone;
    addSinger(to);
  }

  /// A song starts: [singer] sings it.
  void startSong({required String title, required String singer, String? partner}) {
    _songTitle = title;
    _singer = singer;
    _partner = partner;
    _clearVotes();
    lastResult = null;
    addSinger(singer);
    if (partner != null) addSinger(partner);
  }

  /// A song was stopped before the end: no score, and it does not count as sung.
  void cancelSong() {
    _songTitle = null;
    _singer = null;
    _partner = null;
    _clearVotes();
    notifyListeners();
  }

  /// Guest [who] scores the song being sung. Returns why not, or null when it was taken. The singer cannot score themselves.
  /// [phone] is where the vote came from: a phone that joined again under another name does not vote twice.
  String? vote(String who, int score, {String? phone}) {
    if (!scoring) return 'Scoring is off.';
    if (_singer == null) return 'Nobody is singing now.';
    if (who == _singer || who == _partner) return 'You cannot score your own song.';
    if (phone != null) {
      if (_votes.keys.any((name) => name != who && _votePhones[name] == phone)) return 'This phone has given its score already.';
      _votePhones[who] = phone;
    }
    _votes[who] = score.clamp(0, 100);
    notifyListeners();
    return null;
  }

  void _clearVotes() {
    _votes.clear();
    _votePhones.clear();
  }

  int? voteOf(String who) => _votes[who];
  int get voteCount => _votes.length;

  /// The song ended: it counts as sung, and its score is worked out (null: none to show).
  /// [stay] is how much of the song was really sung through, 0 to 1 (a song the host skipped through counts less): it sets the
  /// range of the auto score, 80 to 99 for a whole song, 60 to 79 for half of it, 40 to 59 for none of it (easy: 85 to 99 for a
  /// whole one; hard: 60 to 89).
  SongResult? finishSong({double stay = 1}) {
    final main = _singer, title = _songTitle, partner = _partner;
    if (main == null || title == null) return null;
    final singer = partner == null ? main : duetName(main, partner);
    // A duet counts as a song sung by each of the two, with its score.
    final all = [addSinger(main), if (partner != null) addSinger(partner)];
    for (final stats in all) {
      stats.sung++;
      stats.lastSang = _now();
    }
    SongResult? result;
    if (scoring) {
      if (_votes.isNotEmpty) {
        final avg = (_votes.values.reduce((a, b) => a + b) / _votes.length).round();
        result = SongResult(singer: singer, title: title, score: avg, votes: _votes.length);
      } else if (autoScore) {
        final (none, whole, luck) = switch (scoreLevel) { ScoreLevel.easy => (55, 85, 15), ScoreLevel.normal => (40, 80, 20), ScoreLevel.hard => (25, 60, 30) };
        result = SongResult(singer: singer, title: title, score: none + ((whole - none) * stay.clamp(0.0, 1.0)).round() + _random.nextInt(luck), votes: 0);
      }
    }
    if (result != null) {
      for (final stats in all) {
        stats.scores.add(result.score);
      }
    }
    lastResult = result;
    _songTitle = null;
    _singer = null;
    _partner = null;
    _clearVotes();
    notifyListeners();
    return result;
  }

  /// The party is over: the singers, the votes and the last score are forgotten (the settings stay).
  void reset() {
    singers.clear();
    locked = false;
    lastResult = null;
    _songTitle = null;
    _singer = null;
    _partner = null;
    _clearVotes();
    notifyListeners();
  }

  // ---- kept settings ----

  static const _prefix = 'party_';

  Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      _mode = p.getString('${_prefix}mode') == 'normal' ? QueueMode.normal : QueueMode.fair;
      limit = p.getInt('${_prefix}limit') ?? limit;
      cooldown = p.getInt('${_prefix}cooldown') ?? cooldown;
      preventDuplicates = p.getBool('${_prefix}dups') ?? preventDuplicates;
      allowFirst = p.getBool('${_prefix}first') ?? allowFirst;
      scoring = p.getBool('${_prefix}scoring') ?? scoring;
      autoScore = p.getBool('${_prefix}auto') ?? autoScore;
      scoreLevel = ScoreLevel.values.asNameMap()[p.getString('${_prefix}scoreLevel')] ?? scoreLevel;
      countBreaks = p.getBool('${_prefix}countBreaks') ?? countBreaks;
      instrumentalTimer = p.getBool('${_prefix}instrumentalTimer') ?? instrumentalTimer;
      speakAlways = p.getBool('${_prefix}speakAlways') ?? speakAlways;
      guestsRemove = p.getBool('${_prefix}remove') ?? guestsRemove;
      guestsStop = p.getBool('${_prefix}guestStop') ?? guestsStop;
      singerMelody = p.getBool('${_prefix}singerMelody') ?? singerMelody;
      singerTune = p.getBool('${_prefix}singerTune') ?? singerTune;
      keepSaved = p.getBool('${_prefix}keepSaved') ?? keepSaved;
      shareLists = p.getBool('${_prefix}shareLists') ?? shareLists;
      askCode = p.getBool('${_prefix}askCode') ?? askCode;
      machineNumbers = p.getBool('${_prefix}machineNumbers') ?? machineNumbers;
      lastQueue = LastQueueMode.values.asNameMap()[p.getString('${_prefix}lastQueue')] ?? lastQueue;
      reservedLook = ReservedLook.values.asNameMap()[p.getString('${_prefix}reservedLook')] ?? reservedLook;
      speakNumbers = p.getBool('${_prefix}speak') ?? speakNumbers;
      countdown = p.getBool('${_prefix}countdown') ?? countdown;
      countToWords = p.getBool('${_prefix}countToWords') ?? countToWords;
      countStyle = CountStyle.values.asNameMap()[p.getString('${_prefix}countStyle')] ?? countStyle;
      youtube = p.getBool('${_prefix}youtube') ?? youtube;
      youtubeKeep = YoutubeKeep.values.asNameMap()[p.getString('${_prefix}youtubeKeep')] ?? youtubeKeep;
      endAfterWords = p.getInt('${_prefix}endAfterWords') ?? endAfterWords;
      breakSeconds = p.getInt('${_prefix}breakSeconds') ?? breakSeconds;
      breakCard = p.getBool('${_prefix}breakCard') ?? breakCard;
      getReady = p.getBool('${_prefix}getReady') ?? getReady;
      confetti = p.getInt('${_prefix}confetti') ?? confetti;
      confettiMs = p.getInt('${_prefix}confettiMs') ?? confettiMs;
      confettiAlways = p.getBool('${_prefix}confettiAlways') ?? confettiAlways;
      getReadySeconds = p.getInt('${_prefix}getReadySeconds') ?? getReadySeconds;
      scoreDelay = p.getInt('${_prefix}scoreDelay') ?? scoreDelay;
      scoreCountMs = p.getInt('${_prefix}scoreCountMs') ?? scoreCountMs;
      scoreStyle = ScoreStyle.values.asNameMap()[p.getString('${_prefix}scoreStyle')] ?? scoreStyle;
      ringStyle = RingStyle.values.asNameMap()[p.getString('${_prefix}ringStyle')] ?? ringStyle;
      melodyOn = p.getInt('${_prefix}melodyOn') ?? melodyOn;
      announce = p.getBool('${_prefix}announce') ?? announce;
      closeAppAfter = p.getBool('${_prefix}closeAppAfter') ?? closeAppAfter;
      announceSpeak = p.getBool('${_prefix}announceSpeak') ?? announceSpeak;
      tvSounds = p.getBool('${_prefix}tvSounds') ?? tvSounds;
      keyMemory = KeyMemoryMode.values.where((m) => m.name == p.getString('${_prefix}keyMemory')).firstOrNull ?? keyMemory;
      quietOn = p.getBool('${_prefix}quietOn') ?? quietOn;
      quietFrom = p.getInt('${_prefix}quietFrom') ?? quietFrom;
      quietTo = p.getInt('${_prefix}quietTo') ?? quietTo;
      quietVolume = p.getInt('${_prefix}quietVolume') ?? quietVolume;
      quietNoSongs = p.getBool('${_prefix}quietNoSongs') ?? quietNoSongs;
      photos = p.getBool('${_prefix}photos') ?? photos;
      keepPhotos = p.getBool('${_prefix}keepPhotos') ?? keepPhotos;
      guestSounds = p.getBool('${_prefix}guestSounds') ?? guestSounds;
      guestBoo = p.getBool('${_prefix}guestBoo') ?? guestBoo;
      guestOldPhotos = p.getBool('${_prefix}guestOldPhotos') ?? guestOldPhotos;
      collageText = p.getBool('${_prefix}collageText') ?? collageText;
      collageApp = p.getBool('${_prefix}collageApp') ?? collageApp;
      collageSong = p.getBool('${_prefix}collageSong') ?? collageSong;
      collageSinger = p.getBool('${_prefix}collageSinger') ?? collageSinger;
      collageDate = p.getBool('${_prefix}collageDate') ?? collageDate;
      duetTurns = DuetTurns.values.where((m) => m.name == p.getString('${_prefix}duetTurns')).firstOrNull ?? duetTurns;
      suggestAfter = p.getInt('${_prefix}suggest') ?? suggestAfter;
      idlePage = p.getInt('${_prefix}idlePage') ?? idlePage;
      final pages = p.getString('${_prefix}idlePages');
      if (pages != null) {
        idlePages = {for (final k in IdleKind.values) if (pages.split(',').contains(k.name)) k};
      } else if (p.getBool('${_prefix}suggestRecent') == false) {
        idlePages = {...IdleKind.values}..remove(IdleKind.recent); // the switch there was before
      }
      topVotedOnly = p.getBool('${_prefix}topVoted') ?? topVotedOnly;
      port = p.getInt('${_prefix}port') ?? port;
      hideButtons = p.getInt('${_prefix}hide') ?? hideButtons;
      bgvRotate = p.getBool('${_prefix}bgv') ?? bgvRotate;
      bgvEvery = p.getInt('${_prefix}bgv_every') ?? bgvEvery;
      final host = p.getString('${_prefix}host');
      if (host != null && host.trim().isNotEmpty) hostName = host;
      final party = p.getString('${_prefix}name')?.trim() ?? '';
      partyName = party.isEmpty ? nameDefault : party;
      reservations.setFair(_mode == QueueMode.fair);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString('${_prefix}mode', _mode.name);
      await p.setInt('${_prefix}limit', limit);
      await p.setInt('${_prefix}cooldown', cooldown);
      await p.setBool('${_prefix}dups', preventDuplicates);
      await p.setBool('${_prefix}first', allowFirst);
      await p.setBool('${_prefix}scoring', scoring);
      await p.setBool('${_prefix}auto', autoScore);
      await p.setString('${_prefix}scoreLevel', scoreLevel.name);
      await p.setBool('${_prefix}countBreaks', countBreaks);
      await p.setBool('${_prefix}instrumentalTimer', instrumentalTimer);
      await p.setBool('${_prefix}speakAlways', speakAlways);
      await p.setBool('${_prefix}remove', guestsRemove);
      await p.setBool('${_prefix}guestStop', guestsStop);
      await p.setBool('${_prefix}singerMelody', singerMelody);
      await p.setBool('${_prefix}singerTune', singerTune);
      await p.setBool('${_prefix}keepSaved', keepSaved);
      await p.setBool('${_prefix}shareLists', shareLists);
      await p.setBool('${_prefix}askCode', askCode);
      await p.setBool('${_prefix}machineNumbers', machineNumbers);
      await p.setString('${_prefix}lastQueue', lastQueue.name);
      await p.setString('${_prefix}reservedLook', reservedLook.name);
      await p.setBool('${_prefix}speak', speakNumbers);
      await p.setBool('${_prefix}countdown', countdown);
      await p.setBool('${_prefix}countToWords', countToWords);
      await p.setString('${_prefix}countStyle', countStyle.name);
      await p.setBool('${_prefix}youtube', youtube);
      await p.setString('${_prefix}youtubeKeep', youtubeKeep.name);
      await p.setInt('${_prefix}endAfterWords', endAfterWords);
      await p.setInt('${_prefix}breakSeconds', breakSeconds);
      await p.setBool('${_prefix}breakCard', breakCard);
      await p.setBool('${_prefix}getReady', getReady);
      await p.setInt('${_prefix}confetti', confetti);
      await p.setInt('${_prefix}confettiMs', confettiMs);
      await p.setBool('${_prefix}confettiAlways', confettiAlways);
      await p.setInt('${_prefix}getReadySeconds', getReadySeconds);
      await p.setInt('${_prefix}scoreDelay', scoreDelay);
      await p.setInt('${_prefix}scoreCountMs', scoreCountMs);
      await p.setString('${_prefix}scoreStyle', scoreStyle.name);
      await p.setString('${_prefix}ringStyle', ringStyle.name);
      await p.setInt('${_prefix}melodyOn', melodyOn);
      await p.setBool('${_prefix}announce', announce);
      await p.setBool('${_prefix}closeAppAfter', closeAppAfter);
      await p.setBool('${_prefix}announceSpeak', announceSpeak);
      await p.setBool('${_prefix}tvSounds', tvSounds);
      await p.setString('${_prefix}keyMemory', keyMemory.name);
      await p.setString('${_prefix}duetTurns', duetTurns.name);
      await p.setBool('${_prefix}quietOn', quietOn);
      await p.setInt('${_prefix}quietFrom', quietFrom);
      await p.setInt('${_prefix}quietTo', quietTo);
      await p.setInt('${_prefix}quietVolume', quietVolume);
      await p.setBool('${_prefix}quietNoSongs', quietNoSongs);
      await p.setBool('${_prefix}photos', photos);
      await p.setBool('${_prefix}keepPhotos', keepPhotos);
      await p.setBool('${_prefix}guestSounds', guestSounds);
      await p.setBool('${_prefix}guestBoo', guestBoo);
      await p.setBool('${_prefix}guestOldPhotos', guestOldPhotos);
      await p.setBool('${_prefix}collageText', collageText);
      await p.setBool('${_prefix}collageApp', collageApp);
      await p.setBool('${_prefix}collageSong', collageSong);
      await p.setBool('${_prefix}collageSinger', collageSinger);
      await p.setBool('${_prefix}collageDate', collageDate);
      await p.setInt('${_prefix}suggest', suggestAfter);
      await p.setInt('${_prefix}idlePage', idlePage);
      await p.setString('${_prefix}idlePages', idlePages.map((k) => k.name).join(','));
      await p.setBool('${_prefix}topVoted', topVotedOnly);
      await p.setInt('${_prefix}port', port);
      await p.setInt('${_prefix}hide', hideButtons);
      await p.setBool('${_prefix}bgv', bgvRotate);
      await p.setInt('${_prefix}bgv_every', bgvEvery);
      await p.setString('${_prefix}host', hostName);
      await p.setString('${_prefix}name', partyName);
    } catch (_) {}
  }

  /// A setting was changed on the settings page.
  void changed() {
    notifyListeners();
    save();
  }
}
