/// Tidies the party's sound files once, by itself: the old RemoteTunes/Score and RemoteTunes/Applause folders go. A file that is
/// one of the app's built-in sounds (the owner's downloads they were made from) is deleted; any other sound is someone's own and
/// moves to RemoteTunes/Sounds, keeping what each sound was set to. Nothing else is touched.
library;

import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../tv/tv_log.dart' show TvLog, logProblem;
import 'score_sound.dart';

const defaultScoreFolder = '/storage/emulated/0/RemoteTunes/Score';
const defaultCheerFolder = '/storage/emulated/0/RemoteTunes/Applause';

/// The old folders (tests point these at temp folders).
String scoreFolder = defaultScoreFolder;
String cheerFolder = defaultCheerFolder;

const soundsTidiedKey = 'sounds_tidied';
const soundsTidiedNoteKey = 'sounds_tidied_note';

/// The files the built-in sounds were made from (md5): the same file in an old folder is not needed any more.
final builtInSources = <String>{
  '44f78d97aa4b48998d8e003f53fb572a', // drumroll.mp3
  '3962832a1a6ca4191ffc2ff03ce339e6', // perfect100.mp3
  '917be93a3c72a97f76a2127e497dd438', // fanfare.mp3
  '243ef8a6cf56cb6d39cc6229f91484b9', // applause.mp3
  '00b9d6ad6c94eae48bf0616f5a7a209b', // clap.mp3
  'a8d097aa313fd1bb15affc3558a066aa', // tryagain.mp3
};

/// The old way's names: an unpicked sound was the first file whose name said it.
const _oldHints = {
  PartySound.drumRoll: ['drum', 'roll'],
  PartySound.perfect: ['perfect', '100', 'victory', 'win'],
  PartySound.top: ['fanfare', 'trumpet'],
  PartySound.good: ['applause', 'cheer'],
  PartySound.fair: ['clap', 'polite'],
  PartySound.low: ['try', 'trombone', 'wah', 'fail', 'boo'],
};

Future<String?>? _tidying;

/// Tidies once (later calls wait for the same); the note of what was done, or null if there was nothing to do.
Future<String?> ensureSoundsTidied() => _tidying ??= _tidyOnce();

/// For tests: the next call tidies again.
void forgetSoundsTidied() => _tidying = null;

/// The note of the tidy-up, once (then it is forgotten).
Future<String?> takeSoundsTidiedNote() async {
  final note = await ensureSoundsTidied();
  try {
    final prefs = await SharedPreferences.getInstance();
    final kept = prefs.getString(soundsTidiedNoteKey);
    if (kept == null) return null;
    await prefs.remove(soundsTidiedNoteKey);
    return kept;
  } catch (_) {
    return note;
  }
}

List<File> _sounds(Directory dir) {
  try {
    if (!dir.existsSync()) return const [];
    return [
      for (final e in dir.listSync(followLinks: false))
        if (e is File && soundExtensions.contains(e.path.split('.').last.toLowerCase())) e,
    ]..sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
  } on FileSystemException {
    return const [];
  }
}

String _name(File f) => f.uri.pathSegments.last;

/// What a sound played the old way (null: none or nothing there).
File? _oldFile(PartySound s, String choice, List<File> score, List<File> cheer) {
  if (choice == scoreSoundNone) return null;
  final own = s == PartySound.drumRoll ? score : cheer;
  final other = s == PartySound.drumRoll ? cheer : score;
  for (final f in own) {
    if (_name(f) == choice) return f;
  }
  for (final list in [own, other]) {
    for (final h in _oldHints[s]!) {
      for (final f in list) {
        if (_name(f).toLowerCase().contains(h)) return f;
      }
    }
  }
  if (s == PartySound.drumRoll) return score.isEmpty ? null : score.first;
  if (s == PartySound.good) {
    final others = [for (final e in _oldHints.entries) if (e.key != PartySound.good && e.key != PartySound.drumRoll) ...e.value];
    for (final f in cheer) {
      if (!others.any(_name(f).toLowerCase().contains)) return f;
    }
  }
  return null;
}

Future<String?> _tidyOnce() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(soundsTidiedKey) ?? false) return null;
    final old = [Directory(scoreFolder), Directory(cheerFolder)];
    // (Without the phone's files to look at, e.g. no permission yet: next time.)
    if (!old.first.parent.existsSync()) return null;
    final score = _sounds(old[0]), cheer = _sounds(old[1]);
    if (score.isEmpty && cheer.isEmpty) {
      for (final d in old) {
        _removeIfEmpty(d);
      }
      await prefs.setBool(soundsTidiedKey, true);
      return null;
    }
    final known = <String, bool>{};
    Future<bool> builtIn(File f) async => known[f.path] ??= builtInSources.contains(md5.convert(await f.readAsBytes()).toString());
    // What each sound played, before anything moves.
    final was = <PartySound, File?>{};
    final chose = <PartySound, String>{};
    for (final s in PartySound.values) {
      chose[s] = prefs.getString(s.prefKey) ?? soundBuiltIn;
      was[s] = _oldFile(s, chose[s]!, score, cheer);
    }
    await Directory(soundsFolder).create(recursive: true);
    final movedTo = <String, String>{};
    var removed = 0, moved = 0;
    for (final f in [...score, ...cheer]) {
      if (await builtIn(f)) {
        await f.delete();
        removed++;
        continue;
      }
      var name = _name(f);
      final dot = name.lastIndexOf('.');
      for (var n = 2; File('$soundsFolder/$name').existsSync(); n++) {
        name = '${_name(f).substring(0, dot)} ($n)${_name(f).substring(dot)}';
      }
      try {
        await f.rename('$soundsFolder/$name');
      } on FileSystemException {
        await f.copy('$soundsFolder/$name');
        await f.delete();
      }
      movedTo[f.path] = name;
      moved++;
    }
    for (final s in PartySound.values) {
      if (chose[s] == scoreSoundNone) continue;
      final f = was[s];
      // The app's own sound, or the owner's file where it is now.
      await prefs.setString(s.prefKey, f == null ? soundBuiltIn : (movedTo[f.path] ?? soundBuiltIn));
    }
    for (final d in old) {
      _removeIfEmpty(d);
    }
    final note = [
      if (removed > 0) '$removed removed (now built in)',
      if (moved > 0) '$moved moved to RemoteTunes/Sounds',
    ].join(', ');
    final text = 'Sound files tidied: $note.';
    TvLog.instance.add('sounds: $text');
    await prefs.setString(soundsTidiedNoteKey, text);
    await prefs.setBool(soundsTidiedKey, true);
    return text;
  } catch (e) {
    logProblem('tidying the sound files', e);
    return null;
  }
}

void _removeIfEmpty(Directory d) {
  try {
    if (d.existsSync() && d.listSync().isEmpty) d.deleteSync();
  } catch (_) {}
}
