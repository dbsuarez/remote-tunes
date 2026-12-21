/// What the phone and the TV say to each other (see docs/26_TV_MODE.md): one JSON object per text frame, `t` is the kind.
library;

import 'dart:convert';

/// Phone to TV.
class TvTo {
  TvTo._();
  // cast, castStop, load and stop also carry `serial`, a count (see `TvLink`).
  static const hello = 'hello'; // name, pin or token
  static const load = 'load'; // bytes (base64), title, artist, look (l, e, h, d, s, w: how the words are shown, see `tvLook`)
  static const play = 'play';
  static const pause = 'pause';
  static const stop = 'stop';
  static const seek = 'seek'; // tick
  static const tempo = 'tempo'; // v
  static const gain = 'gain'; // v
  static const bye = 'bye';
  static const cast = 'cast'; // path, port, key, title, artist, art, durationMs, positionMs, playing: play this song of the phone's music
  static const castState = 'castState'; // positionMs, playing
  static const castInfo = 'castInfo'; // title, artist: the song that is playing was edited
  static const castStop = 'castStop';
  static const castNext = 'castNext'; // path, port, key | url: the song that follows, to be got ready
  static const castLyrics = 'castLyrics'; // lines: [[ms, text], ...] of the song that is playing
  static const level = 'level'; // ch: [channels], v (0-100): how loud those instruments (the guide melody) play, changed live
  static const info = 'info'; // key (semitones): what the phone has set, for the TV to show
  static const skin = 'skin'; // bg, surface, surfaceHigh, outline, primary, secondary, radius: the colours the owner chose
  static const castQueue = 'castQueue'; // name, items: [{id, t, a, art}]: what follows the song that is playing
  static const catalogue = 'catalogue'; // rows: [{title, cards: [{kind, id, t, sub, art}]}]: the home screen
  static const results = 'results'; // q, cards: [...]: the answer to a search
  static const list = 'list'; // kind, id, offset, total, cards: a page of a list of the library (see `TvCatalogue.list`)
  static const searchText = 'searchText'; // q: what the phone typed for the TV's search box
  static const ytPlay = 'ytPlay'; // name, ids, start, paused: a Tube-oke list the TV plays itself
  // ... with `party` (a song of a party) and `at` (seconds into it) too: the TV then tells how it goes with `TvFrom.yt`.
  static const ytPause = 'ytPause'; // on: a party's video waits, or goes on
  static const ytStop = 'ytStop';
  static const ytVolume = 'ytVolume'; // volume (0-1): the share of its sound a party's video plays at (quiet hours)
  // A party's MP3: id, title, artist, lines [[ms, text], ...] (its timed words), at (seconds), paused, volume, and where it is:
  // file (this TV's own party), rel (its path under RemoteTunes), name and size (a copy of the TV's own of that name and size is
  // played), else path, port, key (fetched from the phone as it plays). The TV tells how it goes with `TvFrom.yt` (and `ms`).
  static const mp3Play = 'mp3Play';
  static const mp3Pause = 'mp3Pause'; // on: it waits, or goes on
  static const mp3Volume = 'mp3Volume'; // volume (0-1)
  static const mp3Stop = 'mp3Stop';
  static const mp3sAsk = 'mp3sAsk'; // which MP3s the TV has (it answers with `TvFrom.mp3s`)
  static const bgv = 'bgv'; // path, port, key, name, size, send (true: keep a copy first): the video behind the karaoke words; none: the TV's own background
  static const kqueue = 'kqueue'; // now: text or null, next: [text, ...]: the karaoke song on the TV and the ones waiting
  static const party = 'party'; // kind: idle (heading, ranked, qr, rows [{n, t, a, e}]) | score (singer, title, score, votes) | wait (title, artist: the song is being got ready) | next (singer, title, artist) | count (n) | none; idle may also have typed, title, artist (the number being typed and its song; not t: that is the kind), typing (typed, title, artist) is a number typed while a song is sung, and music (left, of) the instrumental timer (typing may have left, of too): what the party stage shows between songs, shown over the TV's screen
  static const collage = 'collage'; // jpg (base64): the photo collage of the song just sung, shown over everything; none: it goes
  static const say = 'say'; // text: said aloud by the TV's own voice (answered with `unsaid` when it has none)
  static const sound = 'sound'; // path, port, key: a sound of the phone (after a song) to play
  static const hush = 'hush'; // that sound stops
  static const logAsk = 'logAsk'; // the phone wants the TV's log (answered with `log`)
  static const logSaved = 'logSaved'; // ok, message: what became of the log the TV sent
  static const unload = 'unload'; // the karaoke song on the TV is put away and the TV shows its home screen again
  static const spaceAsk = 'spaceAsk'; // the phone wants to copy the songs to the TV: how much room, and what it has (answered with `space`)
  static const copy = 'copy'; // port, key, files: [[i, rel, size], ...]: fetch these from the phone (see tv_copy.dart)
  static const copyStop = 'copyStop';
  static const logsAsk = 'logsAsk'; // have: [file names]: the logs saved on the TV that the phone has not got (answered with `logs`)
  static const access = 'access'; // open the TV's page for "All files access" (the copy needs it)
}

/// TV to phone.
class TvFrom {
  TvFrom._();
  static const welcome = 'welcome'; // token, tv, holds (waits for a phone whose line broke), kept (still has what it was playing), heard (the `serial` of the last change it heard), sounds (it can do `say` and `sound`)
  static const bye = 'bye'; // the TV ends it on purpose: do not come back
  static const denied = 'denied'; // why
  static const loaded = 'loaded';
  static const loading = 'loading'; // the sounds are still being got ready for the song sent (a big soundfont takes a slow TV a while): wait on
  static const state = 'state'; // playing, done, tick, total
  static const error = 'error'; // message
  static const yt = 'yt'; // id, on, at (seconds), over, problem, code | id, stopped (Stop on the remote): how a party's video goes
  static const mp3s = 'mp3s'; // files: [[name, size], ...]: the MP3s of the TV's RemoteTunes/MP3s
  static const unsaid = 'unsaid'; // text: the TV has no voice to say it with
  static const note = 'note'; // text: something went wrong on the TV (a phone writes it in its log, as it does every message)
  static const log = 'log'; // name, version, system, lines, playback: the TV's log; asked: the phone asked for it (else the person pressed Send log on the TV)
  static const space = 'space'; // writable, free, total (bytes; free and total may be missing), files: [[rel, size], ...] under RemoteTunes
  static const copying = 'copying'; // done, total (bytes), file, n, of (files)
  static const logs = 'logs'; // files: [[name, text], ...], the newest first
  static const copied = 'copied'; // ok, failed (files), stopped
  static const ask = 'ask'; // what: next, previous, tempoUp, tempoDown, keyUp, keyDown, toggle, seekBack, seekForward (the person pressed it on the TV's remote)
  // Library asks: list {kind, id, offset}, playAll {kind, id, startId, shuffle}, queue {id, next}.
  // Karaoke asks: klist {q, offset} (answered with a `list` of kind `karaoke`, id = q), kplay {id} (sing now), kreserve {id}, kstop.
  // More asks: playItem {id} (a song of the queue), browse (the home screen), search {q}, open {kind, id} (a card), typing (the TV
  // is searching: the phone may type), shuffle, repeat.
}

/// The service name the TV is found by on the network.
const tvServiceType = '_remotetunes-tv._tcp';

/// The name a phone is found by on the network, by a TV that wants to be connected to it (see `PhoneDoor`).
const phoneServiceType = '_remotetunes-phone._tcp';

/// The port a TV tries first (another is taken when it is busy).
const tvPort = 8766;

/// How often each side asks the other if it is there; no answer by the next time means the line is dead.
const tvPingEvery = Duration(seconds: 15);

String tvEncode(String kind, [Map<String, Object?> data = const {}]) => jsonEncode({'t': kind, ...data});

/// The message in [frame], or null when it is not one.
Map<String, Object?>? tvDecode(Object? frame) {
  if (frame is! String) return null;
  try {
    final m = jsonDecode(frame);
    if (m is Map<String, dynamic> && m['t'] is String) return m;
  } catch (_) {}
  return null;
}
