import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web/web.dart' as web;

import 'core/computer_hop.dart';
import 'core/pairing_qr.dart';
import 'features/cloud/cloud_pickers.dart';
import 'providers/recent_links.dart';
import 'web/web_app.dart';
import 'web/studio/local_access.dart';
import 'web/studio/phone_api.dart';
import 'web/studio/phone_studio.dart';
import 'web/web_file_picker.dart';
import 'web/web_local_access.dart';
import 'web/web_storage.dart';

/// Web Controller entry point (docs/17_WEB_CONTROLLER.md).
///
///   flutter run -d chrome -t lib/main_web.dart
///   flutter build web -t lib/main_web.dart
///
/// Controller only: no audio, no database, no local network. Everything here
/// must stay free of phone-only code (test/web_safety_test.dart checks it).
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Flutter on the web draws to a canvas; this also exposes the controls to
  // screen readers and browser automation.
  SemanticsBinding.instance.ensureSemantics();
  final prefs = await SharedPreferences.getInstance();
  final storage = WebStorage(prefs);
  final localStore = IdbLocalStore();
  // Opened from a Player's QR code? Read it before Flutter rewrites the address.
  final link = PairingQr.fromFragment(Uri.base.fragment);
  // Or jumped here from the internet page, to hear the phone on this computer?
  final hop = ComputerHop.fromFragment(Uri.base.fragment);
  if (hop?.back != null) await storage.setRemoteBack(hop!.back!);
  // Was this page served by a phone ("Play on a computer")? Only a plain http address can be one.
  PhoneApi? phone;
  if (Uri.base.scheme == 'http') {
    final api = PhoneApi(Uri.base.origin);
    if (await api.hello() != null) phone = api;
  }
  runApp(
    ProviderScope(
      overrides: [
        webStorageProvider.overrideWithValue(storage),
        webLaunchLinkProvider.overrideWithValue(link),
        webPhoneProvider.overrideWithValue(phone),
        webHopProvider.overrideWithValue(hop),
        webGoToProvider.overrideWithValue((url) => web.window.location.assign(url)),
        recentLinksStoreProvider.overrideWithValue(WebRecentLinksStore(storage)),
        // Songs to upload are picked from the computer with the browser's file chooser.
        cloudSongPickerProvider.overrideWithValue(pickSongsFromComputer),
        cloudCoverPickerProvider.overrideWithValue((_) => pickCoverFromComputer()),
        cloudNotesPickerProvider.overrideWithValue((_) => pickNotesFromComputer()),
        localSongPickerProvider.overrideWithValue(pickLocalSongs),
        localStoreProvider.overrideWithValue(localStore),
        studioOfflineStartProvider.overrideWithValue(prefs.getBool('rt.web.source_offline') ?? false),
        studioOfflineSaveProvider.overrideWithValue((offline) => prefs.setBool('rt.web.source_offline', offline)),
        localFolderAccessProvider.overrideWithValue(canRememberFolders ? WebFolderAccess(localStore) : null),
        localCoverUrlProvider.overrideWithValue(coverObjectUrl),
      ],
      child: const WebControllerApp(),
    ),
  );
}
