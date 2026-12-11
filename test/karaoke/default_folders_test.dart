import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/backdrop_picker.dart';
import 'package:remote_tunes/features/karaoke/lyric_stage.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';
import 'package:remote_tunes/features/karaoke/stage_backdrop.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory dir;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('default_folders');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  File touch(String rel) => File('${dir.path}/$rel')
    ..createSync(recursive: true)
    ..writeAsBytesSync([1, 2, 3]);

  test('the BGV folder is read by itself, folders inside too, and vob and mpg count as videos', () {
    touch('BGV/View/001.vob');
    touch('BGV/3D/002.MPG');
    touch('BGV/loose.mp4');
    touch('BGV/notes.txt');
    final found = StageBackdrop.bgvVideos('${dir.path}/BGV').map((p) => p.replaceAll(RegExp(r'[\\/]'), '/').split('BGV/').last).toList();
    expect(found, ['3D/002.MPG', 'loose.mp4', 'View/001.vob']);
    expect(StageBackdrop.bgvVideos('${dir.path}/nothing'), isEmpty);
  });

  test('videos can be left out of the rotation, a folder at a time or one by one', () async {
    const root = StageBackdrop.defaultBgvFolder;
    const all = ['$root/Sexy/a.mp4', '$root/Sexy/b.mp4', '$root/View/a.mp4', '$root/loose.mp4'];
    addTearDown(() => StageBackdrop.bgvOff = const {});
    await StageBackdrop.includeFolder('Sexy', false);
    expect(StageBackdrop.onlyChosen(all), [all[2], all[3]]);
    // One of the folder that is out: the others of it stay out.
    await StageBackdrop.includeVideo(all[1], true, all);
    expect(StageBackdrop.onlyChosen(all), [all[1], all[2], all[3]]);
    await StageBackdrop.includeVideo(all[3], false, all);
    expect(StageBackdrop.onlyChosen(all), [all[1], all[2]]);
    // Kept.
    StageBackdrop.bgvOff = const {};
    await StageBackdrop.loadBgvChoice();
    expect(StageBackdrop.onlyChosen(all), [all[1], all[2]]);
    await StageBackdrop.includeFolder('Sexy', true);
    await StageBackdrop.includeFolder('', true);
    expect(StageBackdrop.onlyChosen(all), all);
    for (final f in ['Sexy', 'View', '']) {
      await StageBackdrop.includeFolder(f, false);
    }
    expect(StageBackdrop.onlyChosen(all), isEmpty, reason: 'never shows one that was left out');
  });

  testWidgets('the picker can tick several', (tester) async {
    final off = <String>{};
    await tester.pumpWidget(MaterialApp(
      home: BackdropPicker(files: const ['/x/a.mp4', '/x/b.mp4'], root: '/x', title: 't', emptyText: '', video: true, listKey: 'k', isOn: (p) => !off.contains(p), onToggle: (p, on) async => on ? off.remove(p) : off.add(p)),
    ));
    await tester.pump();
    expect(find.byIcon(Icons.check_circle_rounded), findsNWidgets(2));
    await tester.tap(find.byKey(const ValueKey('k-1')));
    await tester.pump();
    expect(off, {'/x/b.mp4'});
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
  });

  test('the BGP folder gives pictures, the SF folder soundfonts', () {
    touch('BGP/a.jpg');
    touch('BGP/more/b.PNG');
    touch('BGP/clip.mp4');
    touch('SF/Big One.sf2');
    touch('SF/other.SF3');
    touch('SF/readme.txt');
    expect(StageBackdrop.bgpPictures('${dir.path}/BGP').length, 2);
    expect(soundfontsIn('${dir.path}/SF').map((p) => p.split(RegExp(r'[\\/]')).last), ['Big One.sf2', 'other.SF3']);
  });

  testWidgets('the background sheet lists the BGV videos and one tap uses one', (tester) async {
    touch('BGV/View/001.vob');
    touch('BGV/Event/005.vob');
    StageBackdrop? result;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            key: const Key('open'),
            onPressed: () async => result = await showModalBottomSheet<StageBackdrop>(
              context: context,
              isScrollControlled: true,
              builder: (_) => BackdropSheet(current: const StageBackdrop(), bgvFolder: '${dir.path}/BGV', bgpFolder: '${dir.path}/BGP'),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.byKey(const Key('open')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('bd-bgv')));
    await tester.tap(find.byKey(const Key('bd-bgv')));
    await tester.pumpAndSettle();
    expect(find.textContaining('005'), findsOneWidget);
    expect(find.byType(GridView), findsOneWidget);
    await tester.tap(find.byKey(const Key('backdrop-folder-View')));
    await tester.pumpAndSettle();
    expect(find.textContaining('005'), findsNothing, reason: 'it is in the other folder');
    await tester.tap(find.byKey(const Key('backdrop-folder-all')));
    await tester.tap(find.byKey(const Key('backdrop-view')));
    await tester.pumpAndSettle();
    expect(find.byType(GridView), findsNothing, reason: 'now a list');
    expect((await SharedPreferences.getInstance()).getBool(backdropAsListKey), isTrue);
    await tester.tap(find.byKey(const ValueKey('bgv-list-0')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('bd-done')));
    await tester.tap(find.byKey(const Key('bd-done')));
    await tester.pumpAndSettle();
    expect(result?.kind, BackdropKind.video);
    expect(result?.path?.replaceAll(RegExp(r'[\\/]'), '/').endsWith('BGV/Event/005.vob'), isTrue);
    // No pictures there: a message, not an empty list.
    await tester.tap(find.byKey(const Key('open')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('bd-bgp')));
    await tester.tap(find.byKey(const Key('bd-bgp')));
    await tester.pumpAndSettle();
    expect(find.textContaining('No pictures found'), findsOneWidget);
  });
}
