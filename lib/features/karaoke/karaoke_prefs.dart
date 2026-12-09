/// Settings of the Karaoke area as a whole (the party's own rules are in party_rules.dart).
library;

import 'package:shared_preferences/shared_preferences.dart';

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

Future<({bool use, bool send})> tvBgvSettings() async {
  try {
    final p = await SharedPreferences.getInstance();
    return (use: p.getBool(karaokeTvBgvKey) ?? true, send: p.getBool(karaokeTvBgvSendKey) ?? false);
  } catch (_) {
    return (use: true, send: false);
  }
}
