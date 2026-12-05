import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/cloud/cloud_config_store.dart';
import 'package:remote_tunes/features/cloud/cloud_models.dart';
import 'package:remote_tunes/features/cloud/cloud_pickers.dart';
import 'package:remote_tunes/web/studio/cloud_studio.dart';
import 'package:remote_tunes/web/studio/local_files.dart';

import 'cloud_studio_test.dart' show FakeAudio;

void main() {
  group('songs picked from this computer', () {
    test('the details come from the folders and the file name', () {
      final c = localCatalog(const [
        LocalSongFile(name: '03 - Roads.mp3', url: 'blob:x/1', folder: 'Portishead/Dummy', size: 10),
        LocalSongFile(name: 'Daft Punk - One More Time.flac', url: 'blob:x/2'),
        LocalSongFile(name: 'plain.wav', url: 'blob:x/3', folder: 'Mixes'),
      ]);
      expect(c.songs.map((s) => s.id).toSet().length, 3, reason: 'every song has its own id');
      final a = c.songs[0];
      expect([a.title, a.artist, a.album, a.track, a.audioKey, a.sizeBytes], ['Roads', 'Portishead', 'Dummy', 3, 'blob:x/1', 10]);
      final b = c.songs[1];
      expect([b.title, b.artist, b.album], ['One More Time', 'Daft Punk', '']);
      final d = c.songs[2];
      expect([d.title, d.artist, d.album], ['plain', '', 'Mixes']);
    });

    test('more songs added later get ids that do not clash', () {
      final first = localCatalog(const [LocalSongFile(name: 'a.mp3', url: 'blob:x/1')]);
      final more = localCatalog(const [LocalSongFile(name: 'b.mp3', url: 'blob:x/2')], start: first.songs.length);
      expect(first.changed(add: more.songs).songs.map((s) => s.id).toSet().length, 2);
    });

    test('a picked file is its own link; a bucket file still joins the public address', () {
      expect(CloudConfig.local.urlFor('blob:https://x/abc'), 'blob:https://x/abc');
      expect(const CloudConfig(publicUrl: 'https://pub.r2.dev').urlFor('songs/1.mp3'), 'https://pub.r2.dev/songs/1.mp3');
    });
  });

  group('the offline switch in the studio', () {
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    testWidgets('with no cloud at all, files from this computer can be listed and played', (tester) async {
      tester.view.physicalSize = const Size(1300, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final audio = FakeAudio();
      var asked = <bool>[];
      await tester.pumpWidget(ProviderScope(
        overrides: [
          cloudConfigProvider.overrideWith((ref) async => const CloudConfig()),
          localSongPickerProvider.overrideWithValue(({required bool folder}) async {
            asked.add(folder);
            return const [
              LocalSongFile(name: '01 - Alpha.mp3', url: 'blob:x/1', folder: 'Band/First'),
              LocalSongFile(name: '02 - Beta.mp3', url: 'blob:x/2', folder: 'Band/First'),
            ];
          }),
        ],
        child: MaterialApp(theme: ThemeData.dark(), home: CloudStudio(audio: () => audio, modeSwitch: const SizedBox())),
      ));
      await settle(tester);
      expect(find.byKey(const Key('studio-source')), findsOneWidget, reason: 'the way to offline is there even before the cloud is set up');

      await tester.tap(find.text('Offline files'));
      await settle(tester);
      expect(find.byKey(const Key('local-pick-folder')), findsOneWidget);

      await tester.tap(find.byKey(const Key('local-pick-folder')));
      await settle(tester);
      expect(asked, [true]);
      expect(find.byKey(const Key('panel-left')), findsOneWidget, reason: 'the studio is shown over the picked songs');
      expect(find.text('Alpha'), findsWidgets);

      await tester.tap(find.text('Alpha').first);
      await settle(tester);
      expect(audio.calls, contains('source blob:x/1'), reason: 'the file itself is what plays');

      // And back online: the cloud side is as it was.
      await tester.tap(find.text('Online'));
      await settle(tester);
      expect(find.byKey(const Key('cloud-studio-setup')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });

    testWidgets('the switch is not there where the browser cannot pick files', (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [cloudConfigProvider.overrideWith((ref) async => const CloudConfig())],
        child: MaterialApp(theme: ThemeData.dark(), home: CloudStudio(audio: FakeAudio.new, modeSwitch: const SizedBox())),
      ));
      await settle(tester);
      expect(find.byKey(const Key('studio-source')), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    });
  });
}
