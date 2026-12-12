import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/direct_connect.dart';
import 'package:remote_tunes/features/karaoke/karaoke_reservations.dart';
import 'package:remote_tunes/features/karaoke/party_invite.dart';
import 'package:remote_tunes/features/karaoke/party_server.dart';

/// A server that does not open a port (the real one is tested over real sockets in party_server_test.dart).
class _QuietServer extends PartyServer {
  _QuietServer(Future<List<String>> Function() addresses)
      : super(reservations: KaraokeReservations(), search: (_, __) => const [], byNumber: (_) => null, nowPlaying: () => null, addressesOf: addresses);

  @override
  Future<void> start({int wanted = 8080}) async {}
}

PartyServer make(Future<List<String>> Function() addresses) => _QuietServer(addresses);

void main() {
  test('the address on the phone\'s own Wi-Fi network is only given while Direct Connect is on', () async {
    var on = false;
    final server = PartyServer(reservations: KaraokeReservations(), search: (_, __) => const [], byNumber: (_) => null, nowPlaying: () => null, addressesOf: () async => ['192.168.100.11', '192.168.49.1'], directOn: () => on);
    expect((await server.urls()).join(' '), allOf(contains('192.168.100.11'), isNot(contains('192.168.49.1'))));
    expect((await server.hostUrls()).join(' '), isNot(contains('192.168.49.1')));
    on = true;
    expect((await server.urls()).join(' '), allOf(contains('192.168.100.11'), contains('192.168.49.1')));
    server.dispose();
  });

  Future<void> open(WidgetTester tester, PartyServer server) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: PartyInviteSheet(server: server, port: 0))));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 30));
    }
  }

  testWidgets('the invitation shows a QR code, the room code, the address and the number of guests', (tester) async {
    final server = make(() async => ['192.168.1.20']);
    addTearDown(() => tester.runAsync(server.stop));
    await open(tester, server);
    expect(find.byKey(const Key('party-qr')), findsOneWidget);
    expect(find.text(server.room), findsOneWidget);
    expect(find.textContaining('192.168.1.20'), findsOneWidget);
    expect(find.text('Nobody has joined yet'), findsOneWidget);
    server.guestCount.value = 2;
    await tester.pump();
    expect(find.text('2 joined'), findsOneWidget);
  });

  testWidgets('with no Wi-Fi it says so instead of showing a code that leads nowhere', (tester) async {
    final server = make(() async => const []);
    addTearDown(() => tester.runAsync(server.stop));
    await open(tester, server);
    expect(find.byKey(const Key('party-no-network')), findsOneWidget);
    expect(find.byKey(const Key('party-qr')), findsNothing);
  });

  group('Direct Connect', () {
    final calls = <String>[];
    var refuse = <String>[];
    var allow = true;
    setUp(() {
      calls.clear();
      refuse = [];
      allow = true;
      DirectConnect.instance = DirectConnect(ask: (what) async {
        calls.add('ask $what');
        return allow;
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('remotetunes/direct'), (call) async {
        calls.add(call.method);
        if (call.method == 'stop') return null;
        if (refuse.isNotEmpty) throw PlatformException(code: refuse.removeAt(0), message: 'nearby');
        return {'ssid': 'DIRECT-RT-Karaoke', 'pass': '12345678', 'ip': '192.168.49.1'};
      });
    });
    tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('remotetunes/direct'), null));

    testWidgets('on with no Wi-Fi: first the code of the network, then that of the page; off again', (tester) async {
      tester.view.physicalSize = const Size(1200, 2600);
      addTearDown(tester.view.reset);
      refuse = ['permission'];
      final server = make(() async => const []);
      addTearDown(() => tester.runAsync(server.stop));
      await open(tester, server);
      await tester.tap(find.byKey(const Key('direct-switch')));
      await tester.pumpAndSettle();
      expect(calls, ['start', 'ask nearby', 'start']);
      expect(find.byKey(const Key('party-no-network')), findsNothing);
      expect(find.byKey(const Key('party-qr')), findsOneWidget);
      expect(find.textContaining('DIRECT-RT-Karaoke'), findsOneWidget);
      expect(find.textContaining('12345678'), findsOneWidget);
      expect(find.byKey(const Key('party-url')), findsNothing);
      await tester.tap(find.byKey(const Key('direct-step-page')));
      await tester.pumpAndSettle();
      expect(find.textContaining('http://192.168.49.1:'), findsOneWidget);
      await tester.tap(find.byKey(const Key('direct-switch')));
      await tester.pumpAndSettle();
      expect(calls.last, 'stop');
      expect(find.byKey(const Key('party-no-network')), findsOneWidget);
    });

    test('why it cannot be turned on is said', () async {
      final d = DirectConnect.instance;
      for (final (code, word) in const [('wifi_off', 'Wi-Fi'), ('location_off', 'Location'), ('unsupported', 'hotspot'), ('failed', 'Try again')]) {
        refuse = [code];
        await d.start();
        expect(d.network, isNull);
        expect(d.busy, isFalse);
        expect(d.problem, contains(word));
      }
      refuse = ['permission'];
      allow = false;
      await d.start();
      expect(d.problem, contains('nearby devices'));
      await d.start();
      expect(d.problem, isNull);
      expect(DirectConnect.codeFor(d.network!), 'WIFI:T:WPA;S:DIRECT-RT-Karaoke;P:12345678;;');
    });
  });
}
