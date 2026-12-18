/// The party's TV: which one the songs are sung on (if any), and what the stage shows there between them.
library;

import 'dart:async';

import '../tv/tv_karaoke_engine.dart';
import 'lyric_stage.dart' show lyricBreakMs;
import 'party_flow.dart';
import 'party_server.dart';
import 'party_suggest.dart';

class PartyTv {
  PartyTv({required this.onChanged, required this.onAsked, required this.onLeft, required this.say});

  /// A TV was taken or let go (the screen draws its name).
  final void Function() onChanged;

  /// Something was pressed on its remote that only the party can do.
  final void Function(String what) onAsked;

  /// The songs are not sung on this one any more: the one being sung goes on from the phone.
  final void Function(TvKaraokeEngine tv) onLeft;
  final void Function(String text) say;

  TvKaraokeEngine? _engine;

  /// The TV the songs are sung on (null: this phone).
  TvKaraokeEngine? get engine => _engine;

  String? _shown;
  String? _shownQueue;
  StreamSubscription<String>? _asks;
  bool _gone = false;

  /// Songs are sung on [tv] from now on.
  void use(TvKaraokeEngine tv) {
    _engine = tv;
    _shown = null;
    _shownQueue = null;
    unawaited(_asks?.cancel());
    _asks = tv.asks.listen(onAsked);
    onChanged();
    say('Songs will play on ${tv.tv}.');
    unawaited(tv.lost.then((_) {
      if (_gone || !identical(_engine, tv)) return;
      _engine = null;
      onChanged();
      say('The TV went away. Songs play on this phone again.');
      onLeft(tv);
    }));
  }

  /// Songs are sung on this phone again.
  void letGo() {
    final old = _engine;
    if (old == null) return;
    old.tellParty({'kind': 'none'});
    _engine = null;
    unawaited(_asks?.cancel());
    onLeft(old);
    unawaited(old.release());
    onChanged();
    say('Songs play on this phone again.');
  }

  /// The TV is told what the stage shows ([now], see [partyOnTv]), the video behind it and the queue: once each time they change.
  void show(Map<String, Object?> now, {String? video, String? picture, String? title, List<String> waiting = const []}) {
    final tv = _engine;
    if (tv == null) return;
    unawaited(tv.tellVideo(video ?? picture, picture: video == null && picture != null));
    final queue = (title, waiting).toString();
    if (queue != _shownQueue) {
      _shownQueue = queue;
      tv.tellQueue(title, waiting);
    }
    final shown = now.toString();
    if (shown == _shown) return;
    _shown = shown;
    tv.tellParty(now);
  }

  /// The TV is let go even with nothing being sung.
  void dispose() {
    _gone = true;
    unawaited(_asks?.cancel());
    final tv = _engine;
    if (tv == null) return;
    tv.tellParty({'kind': 'none'});
    unawaited(tv.release());
  }
}

/// What the TV shows while the party is at this step: the [typed] number (and the song it [found]) and the idle [page] are those
/// of the screen that asks to select a song.
/// [by]: the guest whose number [typed] is (typed on their phone), shown with it.
Map<String, Object?> partyOnTv(PartyFlow flow, {String typed = '', String? by, PartySong? found, IdlePage? page, ({int left, int of})? ring}) {
  switch (flow.step) {
    case PartyStep.score:
      final r = flow.result!;
      final rules = flow.rules;
      return {'kind': 'score', 'singer': r.singer, 'title': r.title, 'score': r.score, 'votes': r.votes, if (r.badge != null) 'badge': r.badge, 'countMs': flow.scoreCountMs, 'style': rules.scoreStyle.name, 'confetti': rules.confetti, 'confettiMs': rules.confettiMs, 'confettiAlways': rules.confettiAlways};
    case PartyStep.select:
      return {
        'kind': 'idle',
        if (typed.isNotEmpty) 'typed': typed,
        if (typed.isNotEmpty && by != null) 'by': by,
        if (found != null) ...{'title': found.title, 'artist': found.artist},
        if (page != null) ...page.toJson(),
      };
    case PartyStep.next:
      final next = flow.announcing.value!;
      return {'kind': 'next', 'singer': next.singer, 'title': next.title, 'artist': next.artist};
    case PartyStep.count:
      return {'kind': 'count', 'n': flow.count.value};
    case PartyStep.opening:
      return {'kind': 'wait', 'title': flow.song!.title, 'artist': flow.song!.artist};
    // A number typed while a song is sung shows over the top of the TV (the words stay in sight).
    case PartyStep.singing || PartyStep.ending:
      // And the instrumental timer (the seconds of music left before the words).
      final timer = ring == null ? const <String, Object?>{} : {'left': ring.left, 'of': ring.of, 'ringStyle': flow.rules.ringStyle.name};
      // And in a long break, the song, the singer and who is next (as 'pause', apart from the typed number's song).
      final card = flow.pause.value;
      final paused = card == null ? const <String, Object?>{} : {'pause': card.toJson()};
      // And near the end, the next singer called to get ready.
      final call = flow.getReady.value;
      final ready = call == null ? const <String, Object?>{} : {'ready': {'singer': call.singer, 'title': call.title}};
      // And how the words' rows count and start afresh (the TV keeps these while the words are sung): the break card's length
      // when it comes sooner than the words' own break, and the countdown dots at the start and after breaks.
      final dots = flow.wordDots;
      final words = <String, Object?>{if (flow.wordsBreakMs < lyricBreakMs) 'breakMs': flow.wordsBreakMs, 'dots': [dots.start, dots.breaks]};
      // And the title card at the start (the TV takes it away by the song's own time).
      final named = flow.titleCard;
      final introMs = flow.introMs;
      if (named != null && introMs > 0) {
        words['intro'] = {'number': named.number, 'title': named.title, 'artist': named.artist, 'singer': named.singer, 'ms': introMs};
      }
      if (typed.isNotEmpty) return {'kind': 'typing', 'typed': typed, if (by != null) 'by': by, if (found != null) ...{'title': found.title, 'artist': found.artist}, ...timer, ...paused, ...ready, ...words};
      return ring == null && card == null && call == null ? {'kind': 'none', ...words} : {'kind': 'music', ...timer, ...paused, ...ready, ...words};
  }
}
