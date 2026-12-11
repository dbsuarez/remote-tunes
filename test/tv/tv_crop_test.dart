import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/core/theme/skin.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';
import 'package:remote_tunes/features/karaoke/stage_backdrop.dart';
import 'package:remote_tunes/features/tv/tv_display_screen.dart';
import 'package:remote_tunes/features/tv/tv_display_server.dart';
import 'package:remote_tunes/features/tv/tv_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../karaoke/karaoke_session_test.dart' show FakeKaraokeEngine, song;

/// Nothing on the TV is cut off: every screen, with long names, on televisions that count their pixels differently and with the
/// large letters of the TV's own settings. With TV_SHOTS set to a folder in the environment the screens are also drawn there, to look at.

const _long = 'Bohemian Rhapsody (Remastered 2011) [Live at Wembley Stadium, London, Friday the Eleventh of July 1986]';
const _who = 'Queen, David Bowie, Freddie Mercury and the Very Long Named Royal Philharmonic Orchestra of Somewhere';

const _tvs = [
  ('1080p box', Size(1920, 1080), 2.0, 1.0),
  ('1080p box, large letters', Size(1920, 1080), 2.0, 1.5),
  ('720p', Size(1280, 720), 1.0, 1.0),
  ('4K', Size(3840, 2160), 4.0, 1.3),
];

void main() {
  final shots = Platform.environment['TV_SHOTS'];

  setUpAll(() async {
    if (shots == null) return;
    final fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    for (final (family, files) in [('Roboto', ['roboto-regular.ttf', 'roboto-bold.ttf', 'roboto-black.ttf']), ('MaterialIcons', ['materialicons-regular.otf'])]) {
      final loader = FontLoader(family);
      for (final f in files) {
        loader.addFont(File('$fonts/$f').readAsBytes().then((b) => ByteData.sublistView(b)));
      }
      await loader.load();
    }
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  TvDisplayServer make() => TvDisplayServer(
        engine: FakeKaraokeEngine(),
        store: SoundfontStore(folder: () async => throw UnimplementedError()),
        name: 'RemoteTunes – the television in the living room upstairs',
        newPin: () => '4821',
      );

  TvDisplay home(TvDisplay d) => d
    ..phone = 'Phone'
    ..rows = [
      for (final title in ['Your Tube-oke lists', 'Playlists', _long])
        TvRow(title: title, cards: [for (var i = 0; i < 12; i++) TvCard(kind: 'playlist', id: '$i', title: i.isEven ? _long : 'Short', sub: _who)]),
    ];
  TvDisplay cast(TvDisplay d) => d
    ..phone = 'Phone'
    ..cast = const TvCast(title: _long, artist: _who, durationMs: 3800000)
    ..playing = true
    ..queueName = 'Next in $_long'
    ..queue = [for (var i = 0; i < 20; i++) TvQueueItem(id: i, title: _long, artist: _who)]
    ..castLines = [for (var i = 0; i < 20; i++) (i * 3000, 'These are the words of line $i and they go on for quite a while')];
  TvDisplay sing(TvDisplay d) => d
    ..phone = 'Phone'
    ..songTitle = _long
    ..songArtist = _who
    ..file = song()
    ..kNext = [for (var i = 0; i < 20; i++) '000007  –  $_long  (Ana Maria Concepcion)'];
  void fill(TvDisplay d, String key, String kind) {
    final list = TvList(total: 30)..loading = false;
    list.cards.addAll([for (var i = 0; i < 30; i++) TvCard(kind: kind, id: '$i', title: _long, sub: _who)]);
    d.lists[key] = list;
  }

  Map<String, Object?> next = {'kind': 'next', 'singer': 'Ana Maria Concepcion de los Santos', 'title': _long, 'artist': _who};
  final screens = <String, (void Function(TvDisplay d), List<String> taps)>{
    'waiting': ((d) {}, []),
    'waiting-error': ((d) => d.error = 'The TV could not open its door on the network.', []),
    'home': (home, []),
    'home-log': ((d) => home(d).logSaid = 'Saved on the phone: RemoteTunes/Logs/a-very-long-name-of-a-file-2026-12-10.txt', []),
    'search-empty': (home, ['tv-tab-search']),
    'library-grid': ((d) => fill(home(d), 'cat|playlists', 'playlist'), ['tv-tab-library']),
    'library-rows': ((d) => fill(home(d), 'cat|songs', 'song'), ['tv-tab-library', 'tv-cat-songs']),
    'karaoke': ((d) => fill(sing(home(d))..file = null..kNow = _long, 'karaoke|', 'song'), ['tv-tab-karaoke']),
    'music': (cast, []),
    'music-queue': (cast, ['tv-pill-queue']),
    'music-words': (cast, ['tv-pill-words']),
    'music-both': (cast, ['tv-pill-words', 'tv-pill-queue']),
    'song': (sing, []),
    'song-bar': (sing, ['key']),
    'song-scroll': ((d) => sing(d).look = const StageBackdrop(layout: StageLayout.scroll), []),
    'party-select': ((d) => d..phone = 'P'..party = {'kind': 'idle'}, []),
    'party-typed': ((d) => d..phone = 'P'..party = {'kind': 'idle', 'typed': '001234', 't': _long, 'a': _who}, []),
    'party-list': ((d) => d..phone = 'P'..party = {'kind': 'idle', 'heading': 'TRY ONE OF THESE', 'rows': [for (var i = 0; i < 8; i++) {'n': 1000 + i, 't': _long, 'a': _who}]}, []),
    'party-scores': ((d) => d..phone = 'P'..party = {'kind': 'idle', 'heading': 'TOP SCORES', 'ranked': true, 'rows': [for (var i = 0; i < 8; i++) {'n': i + 1, 't': _who, 'a': _long, 'e': '100'}]}, []),
    'party-join': ((d) => d..phone = 'P'..party = {'kind': 'idle', 'heading': 'SCAN TO JOIN', 'qr': 'http://192.168.18.62:8080/?r=ABCD', 'rows': const []}, []),
    'party-next': ((d) => sing(d).party = next, []),
    'party-wait': ((d) => sing(d).party = {'kind': 'wait', 'title': _long, 'artist': _who}, []),
    'party-count': ((d) => sing(d).party = {'kind': 'count', 'n': 3}, []),
    'party-score': ((d) => sing(d).party = {'kind': 'score', 'singer': 'Ana Maria Concepcion de los Santos', 'title': _long, 'score': 100, 'votes': 12}, []),
  };

  for (final (tvName, size, ratio, letters) in _tvs) {
    for (final MapEntry(key: name, value: (setup, taps)) in screens.entries) {
      testWidgets('$tvName: $name', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = ratio;
        tester.platformDispatcher.textScaleFactorTestValue = letters;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        final server = make();
        server.display.skin = Skin.remoteTunes;
        setup(server.display);
        await tester.pumpWidget(MaterialApp(debugShowCheckedModeBanner: false, theme: ThemeData(brightness: Brightness.dark, fontFamily: shots == null ? null : 'Roboto'), home: TvDisplayScreen(server: server, exitable: false)));
        await tester.pump(const Duration(milliseconds: 400));
        for (final t in taps) {
          t == 'key' ? await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp) : await tester.tap(find.byKey(Key(t)));
          await tester.pump(const Duration(milliseconds: 400));
        }
        await tester.pump(const Duration(seconds: 4));
        await tester.pump(const Duration(seconds: 1));
        if (shots != null && tvName.startsWith('1080p')) {
          await expectLater(find.byType(MaterialApp), matchesGoldenFile(Uri.file('$shots/${letters > 1 ? 'L-' : ''}$name.png')));
        }
        if (name == 'song-bar') expect(tester.getRect(find.byKey(const Key('tv-two-rows'))).bottom, lessThanOrEqualTo(tester.getRect(find.byKey(const Key('tv-play'))).top), reason: 'the buttons do not cover the words');
        // No "overflowed" from any row or column...
        expect(tester.takeException(), isNull);
        // ...and no words outside the picture, other than those of a list that scrolls.
        final picture = tester.getRect(find.descendant(of: find.byKey(const Key('tv-fit')), matching: find.byType(ClipRect)).first).inflate(1);
        for (final e in find.byType(RichText).evaluate()) {
          if (Scrollable.maybeOf(e) != null) continue;
          // The bar of buttons waits below the picture until a key is pressed.
          if (e.findAncestorWidgetOfExactType<AnimatedPositioned>() != null) continue;
          if (e.findAncestorWidgetOfExactType<AnimatedSlide>()?.offset.dy case final dy? when dy > 0) continue;
          final box = e.renderObject! as RenderParagraph;
          if (box.text.toPlainText().isEmpty) continue;
          final at = MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);
          expect(picture.contains(at.topLeft) && picture.contains(at.bottomRight), isTrue, reason: '"${box.text.toPlainText()}" is at $at, the picture is $picture');
        }
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 8));
      });
    }
  }
}
