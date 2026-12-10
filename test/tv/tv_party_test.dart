import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';
import 'package:remote_tunes/features/tv/tv_display_screen.dart';
import 'package:remote_tunes/features/tv/tv_display_server.dart';
import 'package:remote_tunes/features/tv/tv_karaoke_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../karaoke/karaoke_session_test.dart' show FakeKaraokeEngine;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TvDisplayServer tv;
  late TvKaraokeEngine phone;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tv = TvDisplayServer(
      engine: FakeKaraokeEngine(),
      store: SoundfontStore(folder: () async => throw UnimplementedError()),
      name: 'TV',
      newPin: () => '1234',
      pollEvery: const Duration(milliseconds: 20),
    );
    final port = await tv.start(port: 0);
    phone = await TvKaraokeEngine.connect('127.0.0.1', port, phoneName: 'Phone', pin: '1234');
  });

  tearDown(() async {
    await phone.release();
    await tv.stop();
  });

  Future<void> until(bool Function() ok) async {
    for (var i = 0; i < 150 && !ok(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(ok(), isTrue);
  }

  test('the TV keeps what the party stage shows between songs, and drops it on none', () async {
    phone.tellParty({'kind': 'idle', 'heading': 'RECENTLY PLAYED', 'rows': [{'n': 7, 't': 'Boom', 'a': 'Vengaboys'}]});
    await until(() => tv.display.party != null);
    expect(tv.display.party!['kind'], 'idle');
    phone.tellParty({'kind': 'score', 'singer': 'Ana', 'title': 'Boom', 'score': 91, 'votes': 2});
    await until(() => tv.display.party?['kind'] == 'score');
    phone.tellParty({'kind': 'none'});
    await until(() => tv.display.party == null);
    phone.tellParty({'kind': 'nonsense'});
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(tv.display.party, isNull, reason: 'only the two known kinds are kept');
  });

  testWidgets('the TV draws the song table, then the score, over its screen', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final server = TvDisplayServer(engine: FakeKaraokeEngine(), store: SoundfontStore(folder: () async => throw UnimplementedError()), name: 'TV', newPin: () => '1234');
    await tester.pumpWidget(MaterialApp(home: TvDisplayScreen(name: 'TV', server: server)));
    await tester.pump(const Duration(milliseconds: 300));
    server.display.party = {'kind': 'idle', 'heading': 'TRY ONE OF THESE', 'rows': [{'n': 7, 't': 'Boom Boom', 'a': 'Vengaboys'}]};
    server.display.changed();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('tv-party-select')), findsOneWidget);
    expect(find.text('Boom Boom'), findsOneWidget);
    server.display.party = {'kind': 'score', 'singer': 'Ana', 'title': 'Boom Boom', 'score': 91, 'votes': 2};
    server.display.changed();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('party-score')), findsOneWidget);
    await tester.pump(const Duration(seconds: 7));
    expect(tester.widget<Text>(find.byKey(const Key('party-score'))).data, '91');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
