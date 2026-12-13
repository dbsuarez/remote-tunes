import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:quick_actions/quick_actions.dart';

const shortcutPlayer = 'player';
const shortcutAmbience = 'ambience';
const shortcutAudiobooks = 'audiobooks';
const shortcutCloud = 'cloud';
const shortcutOnline = 'online';
const shortcutKaraoke = 'karaoke';

/// The extra home-screen icons (IconLauncherActivity): each opens its screen, and leaving that screen leaves the app.
const shortcutPartyIcon = 'party_icon';
const shortcutAmbienceIcon = 'ambience_icon';

/// The home-screen icon the app was started from (read once at start, before the first screen: see [readStartedFor]).
String? startedFor;

/// Asks Android which icon started the app, so a Party start shows no other screen first.
Future<void> readStartedFor() async {
  try {
    startedFor = await const MethodChannel('remotetunes/icons').invokeMethod<String>('startedFor').timeout(const Duration(milliseconds: 400));
  } catch (_) {
    startedFor = null;
  }
}

/// Leaves the app, as Back on its first screen does (a test puts its own here).
Future<void> Function() leaveTheApp = SystemNavigator.pop;

/// The choices shown when the app's icon on the home screen is held.
abstract class LauncherShortcuts {
  /// Calls [onChosen] with the shortcut the app was opened by, now or later.
  Future<void> listen(void Function(String type) onChosen);

  /// Offers Ambience under [ambienceName], Karaoke, the Cloud Library and the audio books: four, as many as
  /// home screens show. (The icon itself opens the player.)
  Future<void> set(String ambienceName);
}

class PhoneLauncherShortcuts implements LauncherShortcuts {
  static const _actions = QuickActions();

  @override
  Future<void> listen(void Function(String type) onChosen) async {
    try {
      await _actions.initialize(onChosen);
    } catch (_) {
      // No shortcuts here (not a phone).
    }
  }

  @override
  Future<void> set(String ambienceName) async {
    try {
      await _actions.setShortcutItems([
        ShortcutItem(type: shortcutAmbience, localizedTitle: ambienceName, icon: 'ic_shortcut_ambience'),
        const ShortcutItem(type: shortcutKaraoke, localizedTitle: 'Karaoke', icon: 'ic_shortcut_karaoke'),
        const ShortcutItem(type: shortcutCloud, localizedTitle: 'Cloud Library', icon: 'ic_shortcut_cloud'),
        const ShortcutItem(type: shortcutAudiobooks, localizedTitle: 'Audio Books', icon: 'ic_shortcut_audiobooks'),
      ]);
    } catch (_) {}
  }
}

final launcherShortcutsProvider = Provider<LauncherShortcuts>((ref) => PhoneLauncherShortcuts());
