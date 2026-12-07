import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:remote_tunes/web/play_where.dart';
import 'package:remote_tunes/web/studio/phone_api.dart';
import 'package:remote_tunes/web/studio/phone_studio.dart';
import 'package:remote_tunes/web/web_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('a choice is remembered by its code, and the old switches still count', () async {
    for (final c in [PlayChoice.onPhone, PlayChoice.inSync, for (final f in PlayFrom.values) PlayChoice(PlayMode.standalone, f)]) {
      expect(PlayChoice.fromCode(c.code), c);
    }
    expect(PlayChoice.fromCode('nonsense'), isNull);

    SharedPreferences.setMockInitialValues({});
    expect(WebStorage(await SharedPreferences.getInstance()).playChoice, isNull, reason: 'never chosen: the question is put');
    SharedPreferences.setMockInitialValues({'rt.web.play_here': false});
    expect(WebStorage(await SharedPreferences.getInstance()).playChoice, PlayChoice.onPhone);
    SharedPreferences.setMockInitialValues({'rt.web.play_here': true, 'rt.web.source_offline': true});
    expect(WebStorage(await SharedPreferences.getInstance()).playChoice, const PlayChoice(PlayMode.standalone, PlayFrom.files));
  });

  testWidgets('the picker offers the three ways, and says why one cannot be had', (tester) async {
    tester.view.physicalSize = const Size(600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var chosen = PlayChoice.onPhone;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PlayWhereForm(
          value: chosen,
          onChanged: (c) => chosen = c,
          whyNot: (c) => c.standalone && c.from == PlayFrom.cloud ? 'No cloud here.' : null,
          ask: false,
          onAsk: (_) {},
        ),
      ),
    ));
    expect(find.text('On the phone'), findsOneWidget);
    expect(find.text('Cloud: No cloud here.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('where-sync')));
    await tester.pump();
    expect(chosen, PlayChoice.inSync);
    await tester.tap(find.byKey(const Key('where-from-files')));
    await tester.pump();
    expect(chosen, const PlayChoice(PlayMode.standalone, PlayFrom.files));
    await tester.tap(find.byKey(const Key('where-from-cloud')));
    await tester.pump();
    expect(chosen, const PlayChoice(PlayMode.standalone, PlayFrom.files), reason: 'greyed out');
  });

  testWidgets('a page a phone serves starts with the question; a jump has answered it already', (tester) async {
    tester.view.physicalSize = const Size(900, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    PhoneApi api() => PhoneApi('http://phone', client: MockClient((r) async => http.Response(jsonEncode({'app': 'remotetunes', 'name': 'My phone', 'paired': true, 'cloud': false}), 200)));
    Future<void> open(PhoneStudio studio) async {
      await tester.pumpWidget(ProviderScope(key: UniqueKey(), child: MaterialApp(home: studio)));
      await tester.pumpAndSettle();
    }

    await open(PhoneStudio(api: api()));
    expect(find.text('Where should the music play?'), findsOneWidget);
    expect(find.text('Cloud: The phone has no Cloud Library set up.'), findsOneWidget);
    expect(find.text('Start'), findsOneWidget);

    await open(PhoneStudio(api: api(), hopCode: '123456', initial: PlayChoice.inSync));
    expect(find.text('Where should the music play?'), findsNothing);
    expect(find.text('Playing on: This computer, in-sync'), findsOneWidget);
    await tester.tap(find.byKey(const Key('phone-change')));
    await tester.pumpAndSettle();
    expect(find.text('Where should the music play?'), findsOneWidget);
  });

  testWidgets('at the top of a page it is only an icon, even in a wide window; its tip says where it plays', (tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var pressed = 0;
    for (final (choice, icon) in [
      (PlayChoice.onPhone, Icons.phone_android_rounded),
      (PlayChoice.inSync, Icons.speaker_group_rounded),
      (const PlayChoice(PlayMode.standalone, PlayFrom.cloud), Icons.computer_rounded),
    ]) {
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: PlayWhereButton(choice: choice, onPressed: () => pressed++)))));
      expect(find.byIcon(icon), findsOneWidget);
      expect(find.byType(Text), findsNothing);
      expect(find.byTooltip('Playing on: ${choice.label}. Press to change.'), findsOneWidget);
      await tester.tap(find.byKey(const Key('play-where')));
    }
    expect(pressed, 3);
  });
}
