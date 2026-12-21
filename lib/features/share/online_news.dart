/// A quiet look online when the TV starts: what of the songs and extras is new in the folder (videos left out: they are not
/// ticked unless asked for). Nothing is fetched; the start page and the party only say so.
library;

import 'package:shared_preferences/shared_preferences.dart';

import '../tv/tv_copy.dart' show remoteTunesRoot;
import 'mega_folder.dart';
import 'mega_record.dart';
import 'share_files.dart';

const onlineCheckPref = 'online_check_at_start';

Future<bool> onlineCheckOn() async => (await SharedPreferences.getInstance()).getBool(onlineCheckPref) ?? true;

Future<void> setOnlineCheck(bool on) async => (await SharedPreferences.getInstance()).setBool(onlineCheckPref, on);

/// The link the app gets its songs from: one pasted, else its own.
Future<MegaLink?> megaLinkInUse() async => await keptMegaLink() ?? MegaLink.find(builtInMegaLink);

/// How much is new online for [root] (null: nothing, or it cannot be told now). Files here of the same size are recorded, as
/// the Get screen does.
Future<({int files, int bytes})?> onlineNews({String root = remoteTunesRoot, MegaLink? link, String api = megaApi}) async {
  try {
    final l = link ?? await megaLinkInUse();
    if (l == null) return null;
    final r = await fetchMegaFolder(l, api: api);
    if (r is! MegaOk<MegaFolder>) return null;
    final files = r.value.files;
    final here = shareFilesUnder(root);
    final taken = await megaTaken();
    final adopt = megaAdopt(files, here, taken);
    await megaRecord(adopt);
    final missing = missingByKind(megaTheirs(files), megaMine(files, here, {...taken, ...adopt}));
    var n = 0, bytes = 0;
    for (final e in missing.entries) {
      if (shareUntickedKinds.contains(e.key)) continue;
      n += e.value.files;
      bytes += e.value.bytes;
    }
    return n == 0 ? null : (files: n, bytes: bytes);
  } catch (_) {
    return null;
  }
}
