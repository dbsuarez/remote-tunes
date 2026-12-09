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
