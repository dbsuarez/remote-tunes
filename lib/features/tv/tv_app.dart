import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/skin.dart';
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
