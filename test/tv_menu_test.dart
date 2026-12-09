import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/shell/app_drawer.dart';

void main() {
  Widget drawer({VoidCallback? onTvScreen}) {
    void nothing() {}
    return MaterialApp(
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
          onTvScreen: onTvScreen,
        ),
      ),
    );
  }

  testWidgets('the menu can make this phone a TV screen; a phone that is only a controller does not show it', (tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var opened = 0;
    await tester.pumpWidget(drawer(onTvScreen: () => opened++));
    await tester.tap(find.text('Use this phone as a TV screen'));
    expect(opened, 1);
    await tester.pumpWidget(drawer());
    expect(find.text('Use this phone as a TV screen'), findsNothing);
  });
}
