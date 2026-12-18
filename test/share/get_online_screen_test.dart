import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart' hide KeepAlive;
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/core/keep_alive.dart';
import 'package:remote_tunes/core/screen_awake.dart';
import 'package:remote_tunes/features/share/get_nearby_screen.dart';
import 'package:remote_tunes/features/share/mega_crypto.dart';
import 'package:remote_tunes/features/share/mega_folder.dart';
import 'package:remote_tunes/features/share/mega_get.dart';
import 'package:remote_tunes/features/share/mega_record.dart';
import 'package:remote_tunes/features/share/online_news.dart';
import 'package:shared_preferences/shared_preferences.dart';

MegaFile mf(String rel, int size, [int ts = 1700000000]) => (rel: rel, size: size, ts: ts, handle: 'h$rel', key: Uint8List(16), iv: Uint8List(8));

void main() {
  late Directory mine;
  final link = 'https://mega.nz/folder/AbC123xy#${megaB64Encode(List.generate(16, (i) => i))}';
  String? clip;
  String? typed;
  MegaResult<MegaFolder> folder = const MegaOffline();
  bool wifi = true;
  List<String>? copied;
  GetResult copyResult = (ok: 0, failed: 0, limit: false);
  Map<String, int> takenNow = {};
  bool? result;

  setUp(() {
    mine = Directory.systemTemp.createTempSync('mine_');
    ScreenAwake.setFlag = (_) async {};
    SharedPreferences.setMockInitialValues({});
    clip = 'Here it is: $link';
    typed = null;
    folder = MegaOk((name: 'RemoteTunes', files: [mf('DATA/songs.rtpack', 600000000), mf('DATA/songs.rtidx', 1000), mf('SF/big.sf2', 600000000), mf('BGV/a.mp4', 5000000)]));
    wifi = true;
    copied = null;
    copyResult = (ok: 2, failed: 0, limit: false);
    takenNow = {'DATA/songs.rtpack': 1700000000, 'DATA/songs.rtidx': 1700000000};
    result = null;
  });
  tearDown(() => mine.deleteSync(recursive: true));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  MegaLink? asked;

  Future<void> open(WidgetTester tester, {String? builtIn, bool tv = false}) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => result = await showGetNearby(
            context,
            root: mine.path,
            scan: (_) async => null,
            room: () async => (free: 10000000000, total: 20000000000),
            canWrite: () async => true,
            keepAlive: const _NoKeepAlive(),
            clipboard: () async => clip,
            typeLink: (_) async => typed,
            builtInLink: builtIn,
            tv: tv,
            fetchMega: (l) async {
              asked = l;
              return folder;
            },
            wifi: () async => wifi,
            copyMega: (l, todo, onProgress, onTaken) {
              copied = [for (final f in todo) f.rel];
              takenNow.forEach(onTaken);
              return (run: Future.value(copyResult), stop: () {});
            },
          ),
          child: const Text('go'),
        ),
      ),
    ));
    await tester.tap(find.text('go'));
    await settle(tester);
  }

  testWidgets('Paste the link lists the folder, keeps the link, records what came, and offers Check for updates next', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('get-paste')));
    await settle(tester);
    expect(find.text('From the internet'), findsWidgets);
    expect(tester.widget<CheckboxListTile>(find.byKey(const Key('get-kind-DATA'))).value, isTrue);
    expect(tester.widget<CheckboxListTile>(find.byKey(const Key('get-kind-BGV'))).value, isFalse);
    expect((await keptMegaLink())!.text, link);
    await tester.tap(find.byKey(const Key('get-kind-SF')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('get-them')));
    await settle(tester);
    expect(copied, ['DATA/songs.rtpack', 'DATA/songs.rtidx']);
    expect(find.textContaining('All copied: 2 files'), findsOneWidget);
    expect(await megaTaken(), takenNow);
    expect(find.byKey(const Key('get-check')), findsOneWidget);
    expect(find.byKey(const Key('get-paste')), findsNothing);
    await tester.tap(find.byKey(const Key('get-done')));
    await settle(tester);
    expect(result, isTrue);
  });

  testWidgets('a clipboard without a link asks for it; a wrong one says what a link looks like', (tester) async {
    clip = 'hello';
    typed = 'not a link';
    await open(tester);
    await tester.tap(find.byKey(const Key('get-paste')));
    await settle(tester);
    expect(find.textContaining("isn't a MEGA folder link"), findsOneWidget);
    typed = link;
    await tester.tap(find.byKey(const Key('get-paste')));
    await settle(tester);
    expect(find.byKey(const Key('get-kind-DATA')), findsOneWidget);
  });

  testWidgets('not on Wi-Fi it asks first with the size; Cancel copies nothing', (tester) async {
    wifi = false;
    folder = MegaOk((name: 'RemoteTunes', files: [mf('DATA/songs.rtpack', 1200000000)]));
    await open(tester);
    await tester.tap(find.byKey(const Key('get-paste')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('get-them')));
    await settle(tester);
    expect(find.text('This uses mobile data: 1.2 GB.'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(copied, isNull);
    await tester.tap(find.byKey(const Key('get-them')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('get-mobile-go')));
    await settle(tester);
    expect(copied, ['DATA/songs.rtpack']);
  });

  testWidgets("MEGA's limit says so; what came is recorded", (tester) async {
    copyResult = (ok: 1, failed: 0, limit: true);
    takenNow = {'DATA/songs.rtpack': 1700000000};
    await open(tester);
    await tester.tap(find.byKey(const Key('get-paste')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('get-them')));
    await settle(tester);
    expect(find.text("MEGA's free download limit is reached for now. What came is kept; try again in a few hours."), findsOneWidget);
    expect(await megaTaken(), takenNow);
  });

  testWidgets('a file here of the same size counts as got, and is recorded', (tester) async {
    File('${mine.path}/DATA/songs.rtidx')
      ..createSync(recursive: true)
      ..writeAsBytesSync(List.filled(1000, 0));
    await open(tester);
    await tester.tap(find.byKey(const Key('get-paste')));
    await settle(tester);
    expect(find.descendant(of: find.byKey(const Key('get-kind-DATA')), matching: find.textContaining('1 file,')), findsOneWidget);
    expect(await megaTaken(), {'DATA/songs.rtidx': 1700000000});
  });

  testWidgets('a removed folder says so; Forget the link brings back Paste the link', (tester) async {
    SharedPreferences.setMockInitialValues({megaLinkPref: link});
    folder = const MegaGone();
    await open(tester);
    await tester.tap(find.byKey(const Key('get-check')));
    await settle(tester);
    expect(find.text('That folder is not there any more. Ask for a new link.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('get-forget')));
    await settle(tester);
    expect(find.byKey(const Key('get-paste')), findsOneWidget);
    expect(await keptMegaLink(), isNull);
  });

  testWidgets("the app's own link: Check for updates at once, nothing to paste; Use another link still pastes", (tester) async {
    final own = 'https://mega.nz/folder/OwnLink1#${megaB64Encode(List.generate(16, (i) => 40 + i))}';
    await open(tester, builtIn: own);
    expect(find.byKey(const Key('get-paste')), findsNothing);
    expect(find.byKey(const Key('get-forget')), findsNothing);
    await tester.tap(find.byKey(const Key('get-check')));
    await settle(tester);
    expect(asked!.text, own);
    expect(find.byKey(const Key('get-kind-DATA')), findsOneWidget);
    expect(await keptMegaLink(), isNull, reason: "the app's own link is not kept as a pasted one");
    await tester.tap(find.byKey(const Key('get-them')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('get-other')));
    await settle(tester);
    expect(asked!.text, link);
    expect((await keptMegaLink())!.text, link);
    expect(find.byKey(const Key('get-forget')), findsNothing, reason: 'still listing');
  });

  testWidgets('on a TV: only the internet, the remote starts on Check for updates, and the look at start can be turned off', (tester) async {
    await open(tester, builtIn: link, tv: true);
    expect(find.byKey(const Key('get-scan')), findsNothing, reason: 'a TV has no camera');
    expect(find.text('From a phone nearby'), findsNothing);
    expect(tester.widget<FilledButton>(find.byKey(const Key('get-check'))).autofocus, isTrue);
    expect(tester.widget<SwitchListTile>(find.byKey(const Key('get-auto'))).value, isTrue);
    await tester.tap(find.byKey(const Key('get-auto')));
    await settle(tester);
    expect(await onlineCheckOn(), isFalse);
    wifi = false;
    await tester.tap(find.byKey(const Key('get-check')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('get-them')));
    await settle(tester);
    expect(find.byKey(const Key('get-mobile-data')), findsNothing, reason: 'a TV has no mobile data');
    expect(copied, isNotNull);
  });

  testWidgets('no internet says so', (tester) async {
    folder = const MegaOffline();
    await open(tester);
    await tester.tap(find.byKey(const Key('get-paste')));
    await settle(tester);
    expect(find.text("MEGA can't be reached. Is this phone on the internet?"), findsOneWidget);
  });
}

class _NoKeepAlive extends KeepAlive {
  const _NoKeepAlive();
  @override
  Future<void> hold(String key, String what) async {}
  @override
  Future<void> release(String key) async {}
}
