
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_player.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';
import 'package:remote_tunes/features/tv/tv_display_server.dart';
import 'package:remote_tunes/features/tv/tv_karaoke_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../karaoke/karaoke_session_test.dart' show FakeKaraokeEngine, song;

void main() {
  testWidgets('the TV button moves the sound to the TV from the same place, the remote of the TV asks the phone, and the button brings it back', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(500, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final phoneEngine = FakeKaraokeEngine();
    final tvEngine = FakeKaraokeEngine();
    final server = TvDisplayServer(engine: tvEngine, store: SoundfontStore(folder: () async => throw UnimplementedError()), name: 'Living room', newPin: () => '1234', pollEvery: const Duration(milliseconds: 20));
    final port = await tester.runAsync(() => server.start(port: 0));
    TvKaraokeEngine? connected;
    Future<void> wait([int ms = 150]) async {
      await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
      await tester.pump(const Duration(milliseconds: 50));
    }

    await tester.pumpWidget(MaterialApp(
      home: KaraokePlayerScreen(
        path: '/s/one.kar',
        engine: phoneEngine,
        store: SoundfontStore(folder: () async => throw UnimplementedError()),
        bytes: song().bytes,
        queue: const ['/s/one.kar', '/s/two.kar'],
        connectTv: (_) async => connected = await TvKaraokeEngine.connect('127.0.0.1', port!, phoneName: 'Phone', pin: '1234'),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(phoneEngine.calls, contains('play'));
    phoneEngine.tick = 960;
    await tester.pump(const Duration(milliseconds: 200));

    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('karaoke-tv')));
    });
    await wait(400);
    await wait(400);
    expect(tvEngine.loaded, isNotNull, reason: 'the song was sent to the TV');
    expect(tvEngine.calls, contains('seek 960'), reason: 'from the same place');
    expect(tvEngine.playing, isTrue);
    expect(phoneEngine.calls.last, isNot('play'), reason: 'the phone went quiet');

    // The TV's remote: the key goes up on the phone, and the TV is told the key it is in.
    server.ask('keyUp');
    await wait(300);
    await wait(300);
    expect(server.display.key, 1);

    // Back here again from the same place.
    phoneEngine.calls.clear();
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('karaoke-tv')));
    });
    await wait(300);
    await wait(300);
    expect(phoneEngine.calls, contains('load'));
    expect(phoneEngine.calls, contains('play'));
    expect(connected!.isLost, isTrue);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => server.stop());
    await tester.pump(const Duration(seconds: 1));
  });
}
