/// What came from MEGA: the link kept on the phone, and a record of each file taken (its place → MEGA's time for it).
///
/// MEGA gives a file the time it was put there, not the time on the owner's phone, so the time of a file here cannot be
/// compared with it. A file is fetched when it is not here, when its size differs, or when the record has another MEGA time
/// for it (the owner replaced it). A file here of the same size and not in the record (it came nearby, or by hand) is the same.
library;

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'mega_folder.dart';
import 'share_files.dart';

const megaLinkPref = 'mega_link';

/// The owner's folder: the app gets its songs and extras from here unless another link was pasted. (The owner chose to have it
/// in the app, 2026-12-18.)
const builtInMegaLink = 'https://mega.nz/folder/F3dUWAgJ#z1OrCQDU20V9L26zr_8WYg';
const megaTakenPref = 'mega_taken';

Future<MegaLink?> keptMegaLink() async => MegaLink.find((await SharedPreferences.getInstance()).getString(megaLinkPref) ?? '');

Future<void> keepMegaLink(MegaLink link) async => (await SharedPreferences.getInstance()).setString(megaLinkPref, link.text);

/// Forgets the link (the record stays: it is about the files here).
Future<void> forgetMegaLink() async => (await SharedPreferences.getInstance()).remove(megaLinkPref);

Future<Map<String, int>> megaTaken() async {
  try {
    final m = jsonDecode((await SharedPreferences.getInstance()).getString(megaTakenPref) ?? '{}');
    return {if (m is Map) for (final e in m.entries) if (e.value is int) '${e.key}': e.value as int};
  } catch (_) {
    return {};
  }
}

Future<void> megaRecord(Map<String, int> add) async {
  if (add.isEmpty) return;
  final all = {...await megaTaken(), ...add};
  await (await SharedPreferences.getInstance()).setString(megaTakenPref, jsonEncode(all));
}

/// MEGA's files as shared files (their time: MEGA's, in ms).
List<ShareFile> megaTheirs(List<MegaFile> files) => [for (final f in files) (rel: f.rel, size: f.size, modified: f.ts * 1000)];

/// The files here as `toFetch` and `missingByKind` are to see them beside MEGA's: a file's time is the MEGA time recorded for
/// it, or (not recorded) MEGA's own time, so it is the same when its size is. A sound the app has built in was dropped when it
/// came (recorded as minus MEGA's time): it counts as here until MEGA has another one.
Map<String, ShareFile> megaMine(List<MegaFile> theirs, Map<String, ShareFile> mine, Map<String, int> taken) {
  final out = Map.of(mine);
  for (final f in theirs) {
    final have = mine[f.rel];
    final was = taken[f.rel];
    if (have == null) {
      if (was != null && was < 0) out[f.rel] = (rel: f.rel, size: f.size, modified: -was * 1000);
      continue;
    }
    out[f.rel] = (rel: f.rel, size: have.size, modified: (was?.abs() ?? f.ts) * 1000);
  }
  return out;
}

/// The files here of the same size as MEGA's and not in the record yet: to record now (so a later replaced one is seen).
Map<String, int> megaAdopt(List<MegaFile> theirs, Map<String, ShareFile> mine, Map<String, int> taken) => {
      for (final f in theirs)
        if (!taken.containsKey(f.rel) && mine[f.rel]?.size == f.size) f.rel: f.ts,
    };
