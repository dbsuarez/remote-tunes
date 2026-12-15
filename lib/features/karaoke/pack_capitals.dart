/// "Song names with capitals": the song pack's titles and artists shown with a capital letter on each word. Only how they show:
/// the pack is not changed. The names with capitals are made once and kept in a file beside the pack ([packCapitalsName]), so a
/// start reads them instead of making 60,000 again; the file is made again when a pack changes, when the app's way of writing
/// capitals changes ([_rules]), or by hand ([remakePackCapitals]).
library;

import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import 'song_pack.dart';

/// Where the setting is kept (on unless turned off).
const packCapitalsKey = 'karaoke_pack_capitals';

/// The file of names with capitals, in the song pack's folder (RemoteTunes/DATA).
const packCapitalsName = 'song-names-capitals.txt';

/// Goes up when capitalise() writes names otherwise: the kept names are made again with the new way.
const _rules = 1;

const _head = 'RTCAPS';

/// Whether the pack's song names show with a capital letter on each word.
Future<bool> packCapitalsOn() async {
  try {
    return (await SharedPreferences.getInstance()).getBool(packCapitalsKey) ?? true;
  } catch (_) {
    return true;
  }
}

/// Keeps the choice and shows the songs so at once (the pack in use changes its names; lists made from it are made again).
Future<void> setPackCapitals(bool on) async {
  try {
    await (await SharedPreferences.getInstance()).setBool(packCapitalsKey, on);
  } catch (_) {}
  final pack = SongPack.current;
  if (pack == null) return;
  if (on && _folders != null) return applyPackCapitals(pack, dataFolder: _folders!.$1, packsFolder: _folders!.$2);
  await pack.showCapitals(on);
}

/// The folders of the last songs read (for the setting and the button to make the names again).
(String, String)? _folders;

/// Shows [pack] with capitals: from the kept file when it is still right for the packs of [dataFolder] and [packsFolder], else
/// made now and kept.
Future<void> applyPackCapitals(SongPack pack, {required String dataFolder, required String packsFolder}) async {
  _folders = (dataFolder, packsFolder);
  final file = File('$dataFolder/$packCapitalsName');
  final sign = 'rules=$_rules|${packFilesSign(dataFolder, packsFolder)}';
  final made = await _read(file, sign);
  await pack.showCapitals(true, made: made);
  if (made == null) await _write(file, sign, pack);
}

/// Makes the names with capitals again and keeps them (the Settings button): for names that did not come out right.
Future<void> remakePackCapitals() async {
  final pack = SongPack.current, at = _folders;
  if (pack == null || at == null) return;
  try {
    await File('${at.$1}/$packCapitalsName').delete();
  } catch (_) {}
  await pack.showCapitals(false);
  await applyPackCapitals(pack, dataFolder: at.$1, packsFolder: at.$2);
}

/// The kept names by number, or null when there are none or they were made from other packs.
Future<Map<int, (String, String)>?> _read(File file, String sign) async {
  try {
    if (!file.existsSync()) return null;
    final lines = (await file.readAsString()).split('\n');
    if (lines.length < 2 || lines[0].trim() != '$_head 1' || lines[1].trim() != sign) return null;
    final made = <int, (String, String)>{};
    for (var i = 2; i < lines.length; i++) {
      if (i % 5000 == 0) await Future<void>.delayed(Duration.zero);
      final f = lines[i].split('\t');
      if (f.length < 3) continue;
      final n = int.tryParse(f[0]);
      if (n != null) made[n] = (f[1], f[2].trimRight());
    }
    return made;
  } catch (_) {
    return null;
  }
}

Future<void> _write(File file, String sign, SongPack pack) async {
  final out = StringBuffer('$_head 1\n$sign\n');
  String clean(String s) => s.replaceAll(RegExp(r'[\t\r\n]'), ' ');
  for (final s in pack.capitalsToKeep) {
    out.write('${s.number}\t${clean(s.title)}\t${clean(s.artist)}\n');
  }
  try {
    await file.writeAsString(out.toString(), flush: true);
  } catch (_) {
    // A folder that cannot be written to: the names are made again next time.
  }
}
