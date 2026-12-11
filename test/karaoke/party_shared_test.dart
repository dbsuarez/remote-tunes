import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/party_shared.dart';
import 'package:shared_preferences/shared_preferences.dart';

SharedList list(String id, {String name = 'Favorites'}) =>
    SharedList(id: id, owner: 'secret', by: 'Ana', name: name, songs: const [{'number': 21, 'title': 'Waterloo', 'artist': 'ABBA'}]);

void main() {
  testWidgets('a list given to the host waits, also after a restart, until it is answered', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final first = PartyShared();
    await first.add(list('a'), toHost: true);
    first.dispose();

    final shared = PartyShared();
    await shared.load();
    final taken = <String>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: GuestGifts(shared: shared, onTake: (l) async {
      taken.add(l.name);
      await shared.removeGift(l.id);
      return 'It is in your playlists.';
    }))));
    expect(find.text('From Ana • 1 song'), findsOneWidget);
    await tester.tap(find.text('Accept'));
    await tester.pumpAndSettle();
    expect(taken, ['Favorites']);
    expect(find.byType(Card), findsNothing);
    expect(find.text('It is in your playlists.'), findsOneWidget);

    await shared.add(list('b', name: 'Other'), toHost: true);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('gift-no-b')));
    await tester.pumpAndSettle();
    expect(shared.gifts, isEmpty);
    expect(taken, hasLength(1));
    shared.dispose();
  });
}
