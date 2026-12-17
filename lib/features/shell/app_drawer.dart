import 'package:flutter/material.dart';

import '../to_try/to_try.dart';
import '../to_try/to_try_screen.dart';

/// The menu: shortcuts to the parts of the app, and the pages that are not tabs.
class AppDrawer extends StatelessWidget {
  const AppDrawer({
    super.key,
    required this.onNowPlaying,
    required this.onLyrics,
    required this.onLibrary,
    required this.onPlaylists,
    required this.onSearch,
    required this.onQueue,
    required this.onEqualizer,
    required this.onRemotePlayback,
    required this.onSettings,
    required this.onChangelog,
    required this.onHelp,
    this.onSkins,
    this.onInsights,
    this.onSetlists,
    this.onAmbience,
    this.onYouTube,
    this.onKaraoke,
    this.onComputer,
    this.onTvScreen,
    this.ambienceName = 'Ambience',
    this.youTubeName = 'Tube-oke',
    this.showEqualizer = true,
    this.version,
    this.updateAvailable = false,
  });

  /// The installed version ("1.0.2"), shown under the name.
  final String? version;

  /// A newer version is out: a note under the version opens Settings.
  final bool updateAvailable;

  final VoidCallback onNowPlaying;
  final VoidCallback onLyrics;
  final VoidCallback onLibrary;
  final VoidCallback onPlaylists;
  final VoidCallback onSearch;
  final VoidCallback onQueue;
  final VoidCallback onEqualizer;
  final VoidCallback onRemotePlayback;
  final VoidCallback onSettings;
  final VoidCallback onChangelog;
  final VoidCallback onHelp;

  /// What the library says about itself (null: not shown, e.g. for another phone's library).
  final VoidCallback? onInsights;

  /// Setlists made by the app (null: not here, e.g. as a remote control).
  final VoidCallback? onSetlists;

  /// Calming sounds layered together (null: not shown).
  final VoidCallback? onAmbience;
  final VoidCallback? onYouTube;

  /// The karaoke player for .mid and .kar songs (null: not shown).
  final VoidCallback? onKaraoke;

  /// Play this phone's songs on a computer (null: not shown).
  final VoidCallback? onComputer;

  /// Make this phone a TV screen for another phone to cast to (null: not shown).
  final VoidCallback? onTvScreen;

  /// What the owner calls them.
  final String ambienceName;
  final String youTubeName;

  /// Skin settings (null: not shown).
  final VoidCallback? onSkins;

  /// The equalizer is for this phone's own music only.
  final bool showEqualizer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    /// Closes the menu, then does [action].
    Widget item(IconData icon, String label, VoidCallback action) => ListTile(
          leading: Icon(icon),
          title: Text(label),
          onTap: () {
            Navigator.of(context).pop();
            action();
          },
        );

    return Drawer(
      child: SafeArea(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('RemoteTunes',
                      style: theme.textTheme.titleLarge?.copyWith(color: theme.colorScheme.primary)),
                  if (version != null)
                    Text('Version $version',
                        key: const Key('drawer-version'),
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                ],
              ),
            ),
            if (updateAvailable)
              ListTile(
                key: const Key('drawer-update'),
                dense: true,
                leading: Icon(Icons.system_update_rounded, color: theme.colorScheme.primary),
                title: const Text('A new version is available'),
                onTap: () {
                  Navigator.of(context).pop();
                  onSettings();
                },
              ),
            item(Icons.play_circle_outline_rounded, 'Now Playing', onNowPlaying),
            item(Icons.lyrics_outlined, 'Lyrics', onLyrics),
            item(Icons.library_music_outlined, 'Library', onLibrary),
            item(Icons.queue_music_rounded, 'Playlists', onPlaylists),
            item(Icons.search_rounded, 'Search', onSearch),
            item(Icons.format_list_numbered_rounded, 'Queue', onQueue),
            const Divider(),
            if (onAmbience != null) item(Icons.spa_rounded, ambienceName, onAmbience!),
            if (onYouTube != null) item(Icons.smart_display_rounded, youTubeName, onYouTube!),
            if (onKaraoke != null) item(Icons.mic_external_on_rounded, 'Karaoke', onKaraoke!),
            if (showEqualizer) item(Icons.equalizer_rounded, 'Equalizer', onEqualizer),
            if (onSetlists != null) item(Icons.auto_awesome_rounded, 'Setlists', onSetlists!),
            if (onInsights != null) item(Icons.insights_rounded, 'Insights', onInsights!),
            item(Icons.cast_connected_rounded, 'Remote playback', onRemotePlayback),
            if (onComputer != null) item(Icons.computer_rounded, 'Play on a computer', onComputer!),
            if (onTvScreen != null) item(Icons.tv_rounded, 'Use this phone as a TV screen', onTvScreen!),
            if (onSkins != null) item(Icons.palette_outlined, 'Skin settings', onSkins!),
            item(Icons.settings_rounded, 'Settings', onSettings),
            const Divider(),
            item(Icons.new_releases_outlined, "What's new", onChangelog),
            item(Icons.help_outline_rounded, 'Help', onHelp),
            // The owner's list (Settings > Show "To try"), with how many are left.
            ValueListenableBuilder<bool>(
              valueListenable: toTryShown,
              builder: (context, shown, _) => !shown
                  ? const SizedBox.shrink()
                  : FutureBuilder<List<TryGroup>>(
                      future: toTryList(),
                      builder: (context, snap) => ValueListenableBuilder<Map<String, TryNote>>(
                        valueListenable: toTryMarks,
                        builder: (context, marks, _) {
                          final left = snap.data == null ? null : toTryLeft(snap.data!, marks);
                          final nav = Navigator.of(context);
                          return item(Icons.checklist_rounded, left == null || left == 0 ? 'To try' : 'To try ($left)',
                              () => nav.push(MaterialPageRoute<void>(builder: (_) => const ToTryScreen())));
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
