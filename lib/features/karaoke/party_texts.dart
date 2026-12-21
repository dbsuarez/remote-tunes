/// The words the Karaoke party shows and says (the stage, the TV, the score card, the recap), changeable without a new build:
/// RemoteTunes/Texts/party_texts.txt, one `key = text` a line. A line missing, blank or unknown keeps the built-in text, so a
/// mistake never leaves the screen empty. Words in braces (`{singer}`) are filled in by the app.
library;

import 'dart:io';

import '../tv/tv_copy.dart' show remoteTunesRoot;
import '../tv/tv_log.dart' show logProblem;

/// The folder of the texts (shared nearby, copied to the TV and fetched from the internet like the other extras).
const partyTextsFolder = 'Texts';
const partyTextsFile = '$remoteTunesRoot/$partyTextsFolder/party_texts.txt';

/// Every text: its key, the built-in words, and where it shows (written above it in the file).
const partyTextDefaults = <(String, String, String)>[
  ('intro_sung_by', 'Sung by {singer}', 'Song intro, under the title'),
  ('select_song', 'Select a Song', 'Between songs, the number screen'),
  ('choosing', '{name} is choosing', 'Between songs, while a guest types a number'),
  ('no_song_number', 'No song {number}', 'Between songs, a number with no song'),
  ('next_up', 'NEXT UP', 'Between songs, over the next song'),
  ('pause_singing', '{singer} is singing', 'The song paused, under its title'),
  ('pause_next', 'Next: {next}', 'The song paused, the next one'),
  ('coming_next', 'Next:', 'The coming-up line, first song'),
  ('coming_then', 'Then:', 'The coming-up line, the song after'),
  ('now_playing', 'Now playing:', 'The line along the bottom'),
  ('start_queue', 'Start the queue ({count} waiting)', 'The button when songs wait'),
  ('invite', 'Invite • {count}', 'The invite button, with the guests in'),
  ('get_ready', 'GET READY', 'Near the end of a song, over the next singer'),
  ('no_words', 'This song has no words in it.', 'A song with no words'),
  ('say_next_up', 'Next up: {singer}, {title}', 'Said aloud (announcements on)'),
  ('say_get_ready', 'Get ready, {singer}!', 'Said aloud near the end of a song'),
  ('tier_perfect', 'PERFECT', 'Score 95 and up'),
  ('tier_perfect_line', 'A flawless performance', 'Score 95 and up, the line under it'),
  ('tier_amazing', 'AMAZING', 'Score 90 to 94'),
  ('tier_amazing_line', 'Absolutely outstanding', 'Score 90 to 94, the line under it'),
  ('tier_great', 'GREAT JOB', 'Score 80 to 89'),
  ('tier_great_line', 'Powerful and confident', 'Score 80 to 89, the line under it'),
  ('tier_nice', 'NICE ONE', 'Score 70 to 79'),
  ('tier_nice_line', 'A solid performance', 'Score 70 to 79, the line under it'),
  ('tier_good_try', 'GOOD TRY', 'Score 60 to 69'),
  ('tier_good_try_line', 'You are getting there', 'Score 60 to 69, the line under it'),
  ('tier_keep', 'KEEP SINGING', 'Score under 60'),
  ('tier_keep_line', 'Practice makes perfect', 'Score under 60, the line under it'),
  ('score_votes_one', '{singer} • 1 guest vote', 'Score card, scored by one guest'),
  ('score_votes', '{singer} • {votes} guest votes', 'Score card, scored by guests'),
  ('score_hint', 'Tap to go on', 'Score card, at the bottom'),
  ('recap_title', 'PARTY RECAP', 'The recap at the end of a party'),
  ('recap_last', 'LAST PARTY', 'The recap opened later'),
  ('recap_star', 'STAR OF THE NIGHT', 'The recap, the best average'),
  ('recap_star_line', 'average {average}', 'The recap, under the star'),
  ('recap_best', 'BEST SONG', 'The recap, the best song'),
  ('recap_most', 'MOST SONGS', 'The recap, who sang the most'),
  ('recap_most_line', '{songs} songs', 'The recap, under the most songs'),
  ('recap_favourite', 'SUNG MOST', 'The recap, the song sung most'),
  ('recap_favourite_line', '{times} times', 'The recap, under the song sung most'),
  ('recap_thanks', 'Thanks for singing!', 'The recap with no scores'),
  ('recap_close', 'Tap to close', 'The recap, at the bottom'),
  ('msg_type_number', 'Type a song number first.', 'A message on the stage'),
  ('msg_type_or_reserve', 'Type a song number, or reserve songs first.', 'A message on the stage'),
  ('msg_no_song', 'There is no song {number}.', 'A message on the stage'),
  ('msg_playing', 'Playing {title}.', 'A message on the stage'),
  ('msg_added_one', '1 song added to the queue.', 'A message on the stage'),
  ('msg_added', '{count} songs added to the queue.', 'A message on the stage'),
  ('msg_waiting_already', 'Those songs are waiting already.', 'A message on the stage'),
  ('msg_could_not_play', 'That song could not be played.', 'A message on the stage'),
  ('msg_gift', '{name} gave you a list: "{list}". It is in the host panel, under playlists.', 'A message on the stage'),
];

final _builtIn = {for (final (k, v, _) in partyTextDefaults) k: v};
var _own = <String, String>{};
String? _stamp;

/// The text for [key] (the owner's, or the built-in one), with each `{name}` of [fill] put in.
String partyText(String key, [Map<String, Object?> fill = const {}]) {
  var s = _own[key] ?? _builtIn[key] ?? key;
  fill.forEach((name, value) => s = s.replaceAll('{$name}', '${value ?? ''}'));
  return s;
}

/// The owner's texts of a file's [content]: `key = text` lines; `#` lines, unknown keys and blank texts are left out.
Map<String, String> parsePartyTexts(String content) {
  final out = <String, String>{};
  for (final raw in content.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final eq = line.indexOf('=');
    if (eq <= 0) continue;
    final key = line.substring(0, eq).trim(), text = line.substring(eq + 1).trim();
    if (_builtIn.containsKey(key) && text.isNotEmpty) out[key] = text;
  }
  return out;
}

/// Uses [own] in place of the file's (tests), or the built-in texts (null).
void setPartyTexts(Map<String, String>? own) {
  _own = own ?? {};
  _stamp = null;
}

/// Reads [path] when it is new or changed since the last read (kept by its size and time); true when the texts changed.
Future<bool> loadPartyTexts({String path = partyTextsFile}) async {
  try {
    final f = File(path);
    if (!await f.exists()) {
      final had = _own.isNotEmpty;
      _own = {};
      _stamp = null;
      return had;
    }
    final s = await f.stat();
    final stamp = '$path|${s.size}|${s.modified.millisecondsSinceEpoch}';
    if (stamp == _stamp) return false;
    _stamp = stamp;
    _own = parsePartyTexts(await f.readAsString());
    return true;
  } catch (e) {
    logProblem('party texts: reading $path', e);
    return false;
  }
}

/// The file's text with every key: the owner's [own] lines kept, the others with the built-in words, each under a line
/// saying where it shows.
String partyTextsContent([Map<String, String> own = const {}]) {
  final b = StringBuffer()
    ..writeln('# The words of the Karaoke party. Change the text after "=", keep the key before it and the {words in braces}.')
    ..writeln('# A line taken out or left blank uses the built-in text. A new party reads this file again.')
    ..writeln();
  for (final (k, v, where) in partyTextDefaults) {
    b
      ..writeln('# $where')
      ..writeln('$k = ${own[k] ?? v}');
  }
  return b.toString();
}
