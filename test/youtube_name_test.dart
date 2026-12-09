import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/data/database/app_database.dart';
import 'package:remote_tunes/data/repositories/settings_repository.dart';
import 'package:remote_tunes/features/shell/app_drawer.dart';
import 'package:remote_tunes/features/youtube/youtube_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('the name is Tube-oke until changed; blank or the usual name goes back; long ones are cut', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = SettingsRepository(db);
    expect((await repo.load()).youTubeName, 'Tube-oke');
    await repo.setYouTubeName('  YT-oke  ');
    expect((await repo.load()).youTubeName, 'YT-oke');
    await repo.setYouTubeName('   ');
    expect((await repo.load()).youTubeName, 'Tube-oke');
    await repo.setYouTubeName('Sing');
    await repo.setYouTubeName('Tube-oke');
    expect(await repo.readValue(SettingKeys.youTubeName), isNull);
    await repo.setYouTubeName('x' * 50);
    expect((await repo.load()).youTubeName, hasLength(30));
  });

  testWidgets('the menu and the screen show the name chosen', (tester) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    void nothing() {}
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AppDrawer(
          onNowPlaying: nothing,
          onLyrics: nothing,
          onLibrary: nothing,
          onPlaylists: nothing,
          onSearch: nothing,
          onQueue: nothing,
          onEqualizer: nothing,
          onRemotePlayback: nothing,
          onSettings: nothing,
          onChangelog: nothing,
          onHelp: nothing,
          onYouTube: nothing,
          youTubeName: 'Singalong',
        ),
      ),
    ));
    expect(find.text('Singalong'), findsOneWidget);
    expect(find.text('Tube-oke'), findsNothing);

    SharedPreferences.setMockInitialValues({'rt.youtube.browser': false});
    await tester.pumpWidget(MaterialApp(home: YouTubeScreen(name: 'Singalong', bundled: () async => null)));
    await tester.pump();
    expect(find.widgetWithText(AppBar, 'Singalong'), findsOneWidget);
  });
}
