import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'helpers/ambience_settings_helpers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:remote_tunes/features/ambience/ambience_controller.dart';
import 'package:remote_tunes/features/ambience/ambience_online.dart';
import 'package:remote_tunes/features/ambience/ambience_view.dart';
import 'package:remote_tunes/features/ambience/freesound.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ambience_controller_test.dart' show FakeEngine, FakeFiles, MemoryAmbienceStore;

Map<String, dynamic> result(int id, {String name = 'Rain on tin.wav', String? preview}) => {
      'id': id,
      'name': name,
      'username': 'maker',
      'license': 'http://creativecommons.org/licenses/by/4.0/',
      'duration': 75.4,
      'previews': {'preview-hq-mp3': preview ?? 'https://cdn.freesound.org/previews/$id.mp3'},
    };

void main() {
  group('Freesound', () {
    test('searches with the key in a header and reads what comes back', () async {
      late http.Request asked;
      final client = FreesoundClient(MockClient((request) async {
        asked = request;
        return http.Response(
            jsonEncode({
              'next': 'more',
              'results': [result(7), result(8, preview: 'http://cdn.freesound.org/x.mp3'), result(9, preview: 'https://evil.example/x.mp3'), 'junk'],
            }),
            200);
      }));
      final got = await client.search(' secret ', ' tin rain ', page: 2);
      expect(asked.headers['Authorization'], 'Token secret');
      expect(asked.url.toString(), isNot(contains('secret')));
      expect(asked.url.host, 'freesound.org');
      expect(asked.url.queryParameters, containsPair('query', 'tin rain'));
      expect(asked.url.queryParameters, containsPair('page', '2'));
      expect(asked.url.queryParameters['filter'], 'duration:[10 TO *]');
      expect(got.more, isTrue);
      expect(got.sounds.map((s) => s.id), [7], reason: "only Freesound's own files over https");
      expect(got.sounds.single.credit, '"Rain on tin.wav" by maker, from Freesound (https://freesound.org/s/7/), CC BY');
      await client.search('secret', 'x', long: false);
      expect(asked.url.queryParameters, isNot(contains('filter')));
    });

    test('says plainly what went wrong', () async {
      Future<Object> failing(http.Client client) async {
        try {
          await FreesoundClient(client).search('k', 'rain');
        } catch (e) {
          return e;
        }
        return 'no error';
      }

      final refused = await failing(MockClient((_) async => http.Response('', 401))) as FreesoundException;
      expect(refused.badKey, isTrue);
      expect('${await failing(MockClient((_) async => http.Response('', 429)))}', contains('minute'));
      expect('${await failing(MockClient((_) async => http.Response('', 500)))}', contains('500'));
      expect('${await failing(MockClient((_) async => http.Response('<html>', 200)))}', contains('unexpected'));
      expect('${await failing(MockClient((_) async => throw http.ClientException('off')))}', contains("Couldn't reach"));
    });

    test('downloads a slow preview to the end, and gives up one that stalls', () async {
      final sound = FoundSound.fromJson(result(3))!;
      Stream<List<int>> parts(List<int> waits) async* {
        for (final wait in waits) {
          await Future<void>.delayed(Duration(milliseconds: wait));
          yield [wait % 256];
        }
      }

      FreesoundClient answering(List<int> waits, [int code = 200]) => FreesoundClient(
          MockClient.streaming((request, _) async {
            expect(request.headers, isNot(contains('Authorization')), reason: 'a preview needs no key');
            return http.StreamedResponse(parts(waits), code);
          }),
          const Duration(milliseconds: 200));
      // Longer in all than the wait allowed between two parts.
      expect(await answering([80, 80, 80, 80]).download(sound), [80, 80, 80, 80]);
      await expectLater(answering([10, 600]).download(sound), throwsA(isA<FreesoundException>()));
      await expectLater(answering([10], 404).download(sound), throwsA(isA<FreesoundException>()));
      await expectLater(answering([]).download(sound), throwsA(isA<FreesoundException>()));
    });

    test('names the licences and the Pixabay search', () {
      expect(shortLicense('http://creativecommons.org/publicdomain/zero/1.0/'), 'CC0');
      expect(shortLicense('https://creativecommons.org/licenses/by-nc/4.0/'), 'CC BY-NC');
      expect(shortLicense('Attribution NonCommercial'), 'CC BY-NC');
      expect(shortLicense('Attribution'), 'CC BY');
      expect(shortLicense('Creative Commons 0'), 'CC0');
      expect('${pixabaySearch(' Calm Waves ')}', 'https://pixabay.com/sound-effects/search/Calm%20Waves/');
      expect('${pixabaySearch('')}', 'https://pixabay.com/sound-effects/');
    });
  });

  group('on the screen', () {
    late AmbienceController c;
    late String key;
    late List<String> asked;
    late List<Uri> opened, played;
    Completer<void>? playing;
    Object? refuse;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      c = AmbienceController(engine: FakeEngine(), files: FakeFiles(), store: MemoryAmbienceStore());
      key = 'my-key';
      asked = [];
      opened = [];
      played = [];
      refuse = null;
    });

    AmbienceOnline online() => AmbienceOnline(
          search: (k, words, {page = 1, long = true}) async {
            asked.add('$k|$words|$page|$long');
            if (refuse != null) throw refuse!;
            return (sounds: [FoundSound.fromJson(result(page))!], more: page == 1);
          },
          fetch: (sound, take) => take('/tmp/freesound-${sound.id}.mp3'),
          key: () async => key,
          setKey: (k) async => key = k,
          play: (url) {
            played.add(url);
            return (playing = Completer<void>()).future;
          },
          stop: () async => playing?.complete(),
          open: (page) async {
            opened.add(page);
            return true;
          },
        );

    void screenTest(String name, Future<void> Function(WidgetTester tester) body) {
      testWidgets(name, (tester) async {
        tester.view.physicalSize = const Size(400, 3200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await c.load();
        await tester.pumpWidget(MaterialApp(
          home: AmbienceView(
            controls: c,
            owner: AmbienceOwner(
              pickFile: () async => null,
              addFile: c.addFile,
              addOwnSound: c.addOwnSound,
              removeFile: c.removeFile,
              setMaxVolume: c.setMaxVolume,
              setIcon: c.setIcon,
              online: online(),
              creditOf: c.creditOf,
              setCredit: c.setCredit,
            ),
          ),
        ));
        await tester.pump();
        await body(tester);
        await c.stop();
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 10));
        c.dispose();
      });
    }

    Future<void> tap(WidgetTester tester, String key) async {
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
    }

    Future<void> hold(WidgetTester tester, String id) async {
      // An empty place shows on its group's page.
      if (find.byKey(ValueKey('amb-sound-$id')).evaluate().isEmpty) {
        await tap(tester, 'amb-title');
        await tester.tap(find.byKey(ValueKey('amb-cat-${c.state.sound(id)!.category}')));
        await tester.pumpAndSettle();
      }
      await tester.longPress(find.byKey(ValueKey('amb-sound-$id')));
      await tester.pumpAndSettle();
    }

    screenTest('an empty place is filled from Freesound, with its credit', (tester) async {
      await hold(tester, 'rain');
      await tap(tester, 'amb-find-freesound');
      expect(asked, ['my-key|Morning Rain|1|true']);
      await tester.tap(find.byKey(const ValueKey('amb-fs-play-1')));
      await tester.pump();
      expect(played.single.path, '/previews/1.mp3');
      expect(find.byIcon(Icons.stop_rounded), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('amb-fs-use-1')));
      await tester.pumpAndSettle();
      expect(playing!.isCompleted, isTrue, reason: 'the preview stops');
      expect(find.byType(FreesoundScreen), findsNothing);
      expect(c.state.sound('rain')!.available, isTrue);
      expect(c.state.active, contains('rain'));
      expect(c.creditOf('rain'), startsWith('"Rain on tin.wav" by maker'));
      // And it is listed.
      await inAmbienceSettings(tester, 'amb-credits');
      expect(find.textContaining('by maker'), findsOneWidget);
    });

    screenTest('a new sound from the menu is named first', (tester) async {
      await inAmbienceSettings(tester, 'amb-online');
      expect(asked, isEmpty);
      await tester.enterText(find.byKey(const Key('amb-fs-words')), 'tin');
      await tap(tester, 'amb-fs-search');
      await tap(tester, 'amb-fs-more');
      expect(asked, ['my-key|tin|1|true', 'my-key|tin|2|true']);
      expect(find.byKey(const Key('amb-fs-more')), findsNothing);
      await tap(tester, 'amb-fs-long');
      expect(asked.last, 'my-key|tin|1|false');
      await tester.tap(find.byKey(const ValueKey('amb-fs-use-1')));
      // The wheel on the sound keeps turning behind the question.
      await tester.pump(const Duration(seconds: 1));
      expect(find.widgetWithText(TextField, 'Rain on tin'), findsOneWidget);
      await tap(tester, 'amb-name-save');
      final added = c.state.sounds.singleWhere((s) => s.name == 'Rain on tin');
      expect(c.state.active, contains(added.id));
      expect(c.creditOf(added.id), contains('freesound.org/s/1/'));
    });

    screenTest('without a key it asks for one; a refused key is asked again', (tester) async {
      key = '';
      await hold(tester, 'rain');
      await tap(tester, 'amb-find-freesound');
      await tap(tester, 'amb-fs-get-key');
      expect(opened, [freesoundKeyPage]);
      refuse = const FreesoundException("Freesound didn't accept the key.", badKey: true);
      await tester.enterText(find.byKey(const Key('amb-fs-key')), ' wrong ');
      await tap(tester, 'amb-fs-save-key');
      expect(key, 'wrong');
      expect(find.textContaining("didn't accept"), findsOneWidget);
      refuse = null;
      await tester.enterText(find.byKey(const Key('amb-fs-key')), 'right');
      await tap(tester, 'amb-fs-save-key');
      expect(find.byKey(const ValueKey('amb-fs-1')), findsOneWidget);
    });

    screenTest('Pixabay opens in the browser, and a credit is typed by hand', (tester) async {
      await hold(tester, 'rain');
      await tap(tester, 'amb-find-pixabay');
      expect(opened.single, pixabaySearch('Morning Rain'));
      await c.addFile('rain', '/d/rain.mp3');
      await tester.pumpAndSettle();
      await hold(tester, 'rain');
      await tap(tester, 'amb-credit');
      await tester.enterText(find.byKey(const Key('amb-credit-text')), '  Rain by someone via Pixabay ');
      await tap(tester, 'amb-credit-save');
      expect(c.creditOf('rain'), 'Rain by someone via Pixabay');
      // Another file is another maker's.
      await c.addFile('rain', '/d/other.mp3');
      expect(c.creditOf('rain'), isNull);
      await c.setCredit('rain', 'x');
      await c.removeFile('rain');
      expect(c.creditOf('rain'), isNull);
    });

    test('credits are kept, backed up and restored; the key is not in a backup', () async {
      final store = MemoryAmbienceStore();
      final first = AmbienceController(engine: FakeEngine(), files: FakeFiles(), store: store);
      await first.addFile('rain', '/d/rain.mp3');
      await first.setCredit('rain', 'by me');
      final again = AmbienceController(engine: FakeEngine(), files: FakeFiles(), store: store);
      await again.load();
      expect(again.creditOf('rain'), 'by me');
      final backup = await again.exportData();
      expect(jsonEncode(backup.data), isNot(contains('freesound_key')));
      final other = AmbienceController(engine: FakeEngine(), files: FakeFiles(), store: MemoryAmbienceStore());
      await other.importData(backup.data, backup.files);
      expect(other.creditOf('rain'), 'by me');
      for (final controller in [first, again, other]) {
        controller.dispose();
      }
    });
  });
}
