import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/skin.dart';
import '../../providers/library_providers.dart' show lyricsServiceProvider;
import '../controller/discovery.dart';
import 'tv_display_screen.dart';
import 'tv_party.dart';
import 'tv_protocol.dart';
import 'tv_update_button.dart';

/// What a television starts into: the TV screen and nothing else (the phone does the choosing).
class TvApp extends StatelessWidget {
  const TvApp({super.key, required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final theme = AppTheme.dark(skin: Skin.remoteTunes);
    // The words of the party's MP3s, looked up and kept as the phone's Library keeps them.
    final container = ProviderScope.containerOf(context, listen: false);
    TvParty.findWords = (title, artist) => container.read(lyricsServiceProvider).forTrack(title: title, artist: artist);
    return MaterialApp(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: theme,
      darkTheme: theme,
      themeMode: ThemeMode.dark,
      // A TV's own party runs under the screens (it draws nothing: the TV's screens show it).
      builder: (_, child) => TvPartyHost(child: child ?? const SizedBox.shrink()),
      home: TvDisplayScreen(name: 'RemoteTunes – $name', exitable: false, update: const TvUpdateButton(takeFocus: false), autoParty: true, phones: BonsoirPlayerDiscovery(type: phoneServiceType)),
    );
  }
}
