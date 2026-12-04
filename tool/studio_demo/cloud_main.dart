// The web studio playing real sound in a browser, from public sample songs (to see that the browser plays and seeks):
//   fvm flutter run -d web-server -t tool/studio_demo/cloud_main.dart --web-port 8098
import 'package:flutter/material.dart';
import 'package:remote_tunes/core/theme/app_theme.dart';
import 'package:remote_tunes/features/cloud/cloud_models.dart';
import 'package:remote_tunes/web/studio/cloud_session.dart';
import 'package:remote_tunes/web/studio/studio_shell.dart';

void main() {
  // Another address can be given: --dart-define=BASE=http://localhost:8200 (short files of your own, to see a song end).
  const config = CloudConfig(publicUrl: String.fromEnvironment('BASE', defaultValue: 'https://www.soundhelix.com/examples/mp3'));
  final catalog = CloudCatalog([
    for (var i = 1; i <= 3; i++)
      CloudSong(id: 's$i', title: 'SoundHelix Song $i', artist: i.isEven ? 'SoundHelix' : 'T. Schürger', album: 'Examples', durationSeconds: 300, audioKey: 'SoundHelix-Song-$i.${const String.fromEnvironment('EXT', defaultValue: 'mp3')}'),
  ], [
    const CloudPlaylist(id: 'p', name: 'First three', songIds: ['s1', 's2', 's3']),
  ]);
  final player = CloudPlayer(config: config, catalog: catalog);
  runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.dark(),
    home: ListenableBuilder(listenable: player, builder: (context, _) => StudioShell(session: player, brand: 'RemoteTunes Cloud')),
  ));
}
