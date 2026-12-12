/// Which ways up the app may be shown. The app turns with the phone (upright and both sideways ways), or, with the setting
/// *Turn the screen with the phone* off, stays upright as it always did. A screen that needs its own (the party stage and
/// the TV screen are sideways only; the karaoke player and the full-screen lyrics always turn) holds it while it is open
/// and lets go when it closes: the last one held wins, and with none the app's own choice is back.
library;

import 'package:flutter/services.dart';

class AppOrientation {
  AppOrientation._();

  static const turnable = [DeviceOrientation.portraitUp, DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight];
  static const sideways = [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight];
  static const upright = [DeviceOrientation.portraitUp];

  /// The setting: the app turns with the phone (true, the default) or stays upright.
  static bool get followPhone => _followPhone;
  static bool _followPhone = true;

  /// What the screens that asked hold, in the order they asked (the last one counts).
  static final _held = <Object, List<DeviceOrientation>>{};

  /// What applies now.
  static List<DeviceOrientation> get current => _held.isEmpty ? (_followPhone ? turnable : upright) : _held.values.last;

  /// [owner] (a screen's state) needs [ways] while it is open.
  static void hold(Object owner, List<DeviceOrientation> ways) {
    _held.remove(owner);
    _held[owner] = ways;
    _apply();
  }

  /// [owner] is closing: what was before it comes back.
  static void release(Object owner) {
    if (_held.remove(owner) != null) _apply();
  }

  static void setFollowPhone(bool on) {
    if (on == _followPhone) return;
    _followPhone = on;
    _apply();
  }

  /// For tests: as when the app starts.
  static void reset() {
    _held.clear();
    _followPhone = true;
  }

  static void _apply() => SystemChrome.setPreferredOrientations(current);

  /// Applies the app's choice once at the start.
  static void start({required bool followPhone}) {
    _followPhone = followPhone;
    _apply();
  }
}
