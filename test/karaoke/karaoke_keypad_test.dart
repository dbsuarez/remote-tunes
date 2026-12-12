import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_keypad.dart';
import 'package:remote_tunes/features/karaoke/karaoke_player.dart';
import 'package:remote_tunes/features/karaoke/karaoke_reservations.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';

import 'karaoke_session_test.dart' show FakeKaraokeEngine, song;

KeypadSong? lookup(int n) => switch (n) {
      145 => const KeypadSong('/s/hark.kar', 'Hark the Herald', 'Christmas Song'),
      2 => const KeypadSong('/s/boom.kar', 'Boom Boom', 'Venga Boys'),
      9 => const KeypadSong('/s/nine.kar', 'Nine'),
      _ => null,
    };

void main() {
  group('the reserved songs', () {
    test('RES adds at the end, FIRST at the front, a song is not reserved twice, and the next is taken first', () {
      final r = KaraokeReservations();
      expect(r.reserve('a'), 1);
      expect(r.reserve('b'), 2);
      expect(r.reserve('a'), 0, reason: 'already reserved');
      r.reserveFirst('c');
      expect(r.items, ['c', 'a', 'b']);
      r.reserveFirst('b');
      expect(r.items, ['b', 'c', 'a']);
      r.moveUp(2);
      expect(r.items, ['b', 'a', 'c']);
      r.removeAt(0);
      expect(r.takeNext(), 'a');
      expect(r.next, 'c');
      r.forget('c');
      expect(r.isEmpty, isTrue);
      expect(r.takeNext(), isNull);
    });
  });

  group('the song keypad', () {
    late KaraokeReservations res;
    late List<String> played;

    Future<void> open(WidgetTester tester) async {
      res = KaraokeReservations();
      played = [];
      tester.view.physicalSize = const Size(500, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: SongKeypad(reservations: res, onPlay: played.add, lookup: lookup))));
    }

    Future<void> type(WidgetTester tester, String digits) async {
      for (final d in digits.split('')) {
        await tester.tap(find.byKey(Key('kp-$d')));
      }
      await tester.pump();
    }

    String display(WidgetTester tester) => tester.widget<Text>(find.byKey(const Key('kp-display'))).data!;

    testWidgets('typing a number shows it with leading zeros and the title and artist of that song', (tester) async {
      await open(tester);
      expect(display(tester), '000000');
      await type(tester, '145');
      expect(display(tester), '000145');
      expect(find.text('Hark the Herald'), findsOneWidget);
      expect(find.text('Christmas Song'), findsOneWidget);
      await type(tester, '7');
      expect(find.byKey(const Key('kp-none')), findsOneWidget, reason: 'no song 1457');
    });

    testWidgets('delete takes a digit back and holding it clears the number; there are at most six digits', (tester) async {
      await open(tester);
      await type(tester, '1234567');
      expect(display(tester), '123456');
      await tester.tap(find.byKey(const Key('kp-del')));
      await tester.pump();
      expect(display(tester), '012345');
      await tester.longPress(find.byKey(const Key('kp-del')));
      await tester.pump();
      expect(display(tester), '000000');
    });

    testWidgets('RES reserves and clears the number, FIRST puts a song in front, and LIST shows the order', (tester) async {
      await open(tester);
      await type(tester, '145');
      await tester.tap(find.byKey(const Key('kp-res')));
      await tester.pump();
      expect(res.items, ['/s/hark.kar']);
      expect(display(tester), '000000');
      await type(tester, '2');
      await tester.tap(find.byKey(const Key('kp-res')));
      await type(tester, '9');
      await tester.tap(find.byKey(const Key('kp-first')));
      await tester.pump();
      expect(res.items, ['/s/nine.kar', '/s/hark.kar', '/s/boom.kar']);
      expect(find.text('LIST 3'), findsOneWidget);
      await tester.tap(find.byKey(const Key('kp-list')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('rs-list')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('rs-remove-0')));
      await tester.pumpAndSettle();
      expect(res.items, ['/s/hark.kar', '/s/boom.kar']);
      await tester.tap(find.byKey(const ValueKey('rs-up-1')));
      await tester.pumpAndSettle();
      expect(res.items, ['/s/boom.kar', '/s/hark.kar']);
      // A tap on a song plays it now and takes it out of the list.
      await tester.tap(find.byKey(const ValueKey('rs-1')));
      await tester.pumpAndSettle();
      expect(played, ['/s/hark.kar']);
      expect(res.items, ['/s/boom.kar']);
    });

    testWidgets('a number with no song reserves nothing', (tester) async {
      await open(tester);
      await type(tester, '777');
      await tester.tap(find.byKey(const Key('kp-res')));
      await tester.pump();
      expect(res.isEmpty, isTrue);
      expect(find.textContaining('There is no song 777'), findsOneWidget);
    });

    testWidgets('PLAY plays the typed song now (and drops it from the reserved ones); with no number it plays the first reserved', (tester) async {
      await open(tester);
      res.reserve('/s/hark.kar');
      res.reserve('/s/boom.kar');
      await type(tester, '145');
      await tester.tap(find.byKey(const Key('kp-play')));
      await tester.pump();
      expect(played, ['/s/hark.kar']);
      expect(res.items, ['/s/boom.kar']);
      await tester.tap(find.byKey(const Key('kp-play')));
      await tester.pump();
      expect(played, ['/s/hark.kar', '/s/boom.kar']);
      expect(res.isEmpty, isTrue);
    });
  });

  group('reserved songs in the player', () {
    Future<void> open(WidgetTester tester, FakeKaraokeEngine engine, KaraokeReservations res) async {
      tester.view.physicalSize = const Size(500, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: KaraokePlayerScreen(
          path: '/s/one.kar',
          engine: engine,
          store: SoundfontStore(folder: () async => throw UnimplementedError()),
          bytes: song().bytes,
          reservations: res,
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
    }

    testWidgets('a reserved song makes the next button work and is taken from the list when it starts', (tester) async {
      final engine = FakeKaraokeEngine();
      final res = KaraokeReservations();
      await open(tester, engine, res);
      expect(tester.widget<IconButton>(find.byKey(const Key('karaoke-next-song'))).onPressed, isNull);
      res.reserve('/s/two.kar');
      await tester.pump();
      expect(tester.widget<IconButton>(find.byKey(const Key('karaoke-next-song'))).onPressed, isNotNull);
      engine.calls.clear();
      await tester.tap(find.byKey(const Key('karaoke-next-song')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump(const Duration(milliseconds: 100));
      expect(res.isEmpty, isTrue);
      expect(engine.calls, contains('stop'));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('a song that ends is followed by the first reserved one', (tester) async {
      final engine = FakeKaraokeEngine();
      final res = KaraokeReservations()..reserve('/s/two.kar');
      await open(tester, engine, res);
      engine
        ..done = true
        ..playing = false
        ..tick = 4000;
      for (var i = 0; i < 40 && !res.isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      }
      expect(res.isEmpty, isTrue, reason: 'it was taken to play');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });

  testWidgets('the keypad says whose numbers it takes', (tester) async {
    Future<void> open(String? name) => tester.pumpWidget(MaterialApp(
          home: Scaffold(body: SongKeypad(reservations: KaraokeReservations(), onPlay: (_) {}, lookup: (_) => null, numbersName: name)),
        ));
    await open(null);
    expect(find.text('Type a song number'), findsOneWidget);
    await open('Reyna');
    expect(find.text('Type a Reyna number'), findsOneWidget);
  });
}
