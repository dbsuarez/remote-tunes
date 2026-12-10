import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/controller/discovery.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';
import 'package:remote_tunes/features/player/server/player_advertiser.dart';
import 'package:remote_tunes/features/tv/phone_door.dart';
import 'package:remote_tunes/features/tv/tv_display_screen.dart';
import 'package:remote_tunes/features/tv/tv_display_server.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../karaoke/karaoke_session_test.dart' show FakeKaraokeEngine;

class _Advertiser implements PlayerAdvertiser {
  String? name;
  int? port;
  @override
  Future<void> start({required String name, required int port, required List<String> addresses, String? roomCode}) async {
    this.name = name;
    this.port = port;
  }

  @override
  Future<void> stop() async => name = null;
}

class _Phones implements PlayerDiscovery {
  _Phones(this.list);
  final List<DiscoveredPlayer> list;
  @override
  Stream<List<DiscoveredPlayer>> discover() => Stream.value(list);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TvDisplayServer tv;

  setUp(() {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    tv = TvDisplayServer(
      engine: FakeKaraokeEngine(),
      store: SoundfontStore(folder: () async => throw UnimplementedError()),
      name: 'Living room',
      newPin: () => '1234',
      pollEvery: const Duration(milliseconds: 20),
    );
  });

  test('the TV asks the phone; the phone is told the TV\'s name, address and port, and answers by what it did', () async {
    final asked = <(String, int, String)>[];
    String? answer;
    final advertiser = _Advertiser();
    final door = PhoneDoor(
      advertiser: advertiser,
      phoneName: 'Dan phone',
      onAsk: (host, port, name) async {
        asked.add((host, port, name));
        return answer;
      },
    );
    final doorPort = await door.start();
    expect(advertiser.name, 'Dan phone');
    expect(advertiser.port, doorPort);
    final tvPort = await tv.start(port: 0);

    expect(await tv.callPhone('127.0.0.1', doorPort), 'The phone is connecting.');
    expect(asked.single, ('127.0.0.1', tvPort, 'Living room'));
    answer = 'unknown';
    expect(await tv.callPhone('127.0.0.1', doorPort), contains('does not know this TV'));
    answer = 'busy';
    expect(await tv.callPhone('127.0.0.1', doorPort), contains('busy'));
    answer = 'unreachable';
    expect(await tv.callPhone('127.0.0.1', doorPort), contains('could not reach'));

    await door.stop();
    expect(await tv.callPhone('127.0.0.1', doorPort), contains('did not answer'));
    await tv.stop();
  });

  test('anything but a proper question is refused', () async {
    final door = PhoneDoor(advertiser: _Advertiser(), onAsk: (_, __, ___) async => null);
    final port = await door.start();
    final client = HttpClient();
    final get = await (await client.getUrl(Uri.parse('http://127.0.0.1:$port/tv/connect'))).close();
    expect(get.statusCode, 404);
    final post = await client.postUrl(Uri.parse('http://127.0.0.1:$port/tv/connect'));
    post.write('not json');
    final bad = await post.close();
    expect(bad.statusCode, 400);
    client.close(force: true);
    await door.stop();
  });

  testWidgets('the waiting page lists the phones that are awake, a button asks one', (tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: TvDisplayScreen(server: tv, exitable: false, phones: _Phones(const [DiscoveredPlayer(name: 'Dan phone', host: '127.0.0.1', port: 1)])),
    ));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('tv-phones')), findsOneWidget);
    expect(find.text('Dan phone'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('tv-phone-0')));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    expect(find.byKey(const Key('tv-phone-said')), findsOneWidget, reason: 'the person is told what happened');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
