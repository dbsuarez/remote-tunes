import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/web/web_app.dart' show webStorageProvider;
import 'package:remote_tunes/web/web_crossfade.dart';
import 'package:remote_tunes/web/web_skin.dart';
import 'package:remote_tunes/web/web_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('the ⋮ says how long the crossfade is, and the choice is remembered', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final storage = WebStorage(await SharedPreferences.getInstance());
    await tester.pumpWidget(ProviderScope(
      overrides: [webStorageProvider.overrideWithValue(storage)],
      child: MaterialApp(home: Scaffold(body: Consumer(builder: (context, ref, _) {
        ref.watch(webCrossfadeProvider);
        return WebMoreButton(items: [crossfadeMenuItem(context, ref)]);
      }))),
    ));
    await tester.tap(find.byKey(const Key('web-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Crossfade: Off'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('web-crossfade-3')));
    await tester.pumpAndSettle();
    expect(storage.crossfadeSeconds, 3);
    await tester.tap(find.byKey(const Key('web-more')));
    await tester.pumpAndSettle();
    expect(find.text('Crossfade: 3 seconds'), findsOneWidget);
  });
}
