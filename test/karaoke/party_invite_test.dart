import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
}
