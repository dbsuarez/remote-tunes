/// Settings of the Karaoke area as a whole (the party's own rules are in party_rules.dart).
library;

import 'package:shared_preferences/shared_preferences.dart';

import 'lyric_font.dart' show lyricFontForTv;
import 'lyric_look.dart';
import 'stage_backdrop.dart';

/// Opening Karaoke goes straight to the party screen (off: the list of songs). On unless the owner turned it off.
const karaokeStartPartyKey = 'karaoke_start_party';

Future<bool> startInPartyMode() async {
  try {
    return (await SharedPreferences.getInstance()).getBool(karaokeStartPartyKey) ?? true;
  } catch (_) {
    return true;
  }
}

/// The phone's background videos (RemoteTunes/BGV) also play behind the words on the TV. On unless the owner turned it off.
const karaokeTvBgvKey = 'karaoke_tv_bgv';

/// How a video reaches the TV: streamed from the phone as it plays (off, the default) or sent to the TV first and played from there.
const karaokeTvBgvSendKey = 'karaoke_tv_bgv_send';

/// The words on the TV: the whole song, scrolling (off, the default: two rows at the bottom, as on the party stage).
const karaokeTvScrollKey = 'karaoke_tv_scroll';

/// How the TV shows the words, as the phone does: the layout, how the lines come in, how long a sung one stays, how dark it is
/// behind them (see `StageBackdrop.toJson`).
Future<Map<String, Object?>> tvLook() async {
  var scroll = false;
  try {
    scroll = (await SharedPreferences.getInstance()).getBool(karaokeTvScrollKey) ?? false;
  } catch (_) {}
  final b = await StageBackdrop.load();
  final font = await lyricFontForTv();
  return {'l': (scroll ? StageLayout.scroll : StageLayout.twoLines).name, 'e': b.effect.name, 'h': b.holdMs, 'd': b.dim, ...(await LyricLook.load()).toJson(), if (font != null) 'lf': font};
}

Future<({bool use, bool send})> tvBgvSettings() async {
  try {
    await StageBackdrop.loadBgvChoice();
    final p = await SharedPreferences.getInstance();
    return (use: p.getBool(karaokeTvBgvKey) ?? true, send: p.getBool(karaokeTvBgvSendKey) ?? false);
  } catch (_) {
    return (use: true, send: false);
  }
}

/// Guests can join as soon as the party opens on this phone (its guests' page opens with it), as on the TV and on a karaoke machine.
/// Off: the page opens only from Invite (or a party kept from the last 12 hours). On unless the owner turned it off.
const karaokeGuestsAtOnceKey = 'karaoke_guests_at_once';

Future<bool> guestsJoinAtOnce() async {
  try {
    return (await SharedPreferences.getInstance()).getBool(karaokeGuestsAtOnceKey) ?? true;
  } catch (_) {
    return true;
  }
}

/// The Karaoke list also has the Tube-oke videos and the Library's songs (Videos, MP3, All). Off: only the karaoke songs, and
/// nothing else is read when Karaoke opens. On unless the owner turned it off.
const karaokeShowOthersKey = 'karaoke_show_others';

Future<bool> showOthersInKaraoke() async {
  try {
    return (await SharedPreferences.getInstance()).getBool(karaokeShowOthersKey) ?? true;
  } catch (_) {
    return true;
  }
}
