import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/web/web_app.dart' show webStorageProvider;
import 'package:remote_tunes/web/web_skin.dart';
import 'package:remote_tunes/web/web_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('the skin button lists the skins; a choice changes the page at once and is kept in the browser', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final storage = WebStorage(prefs);
    await tester.pumpWidget(ProviderScope(
      overrides: [webStorageProvider.overrideWithValue(storage)],
      child: const MaterialApp(home: Scaffold(body: WebSkinButton())),
    ));
    final container = ProviderScope.containerOf(tester.element(find.byType(WebSkinButton)));
    expect(container.read(webSkinProvider).id, 'remotetunes');
    await tester.tap(find.byKey(const Key('web-skin')));
    await tester.pumpAndSettle();
    expect(find.text('Midnight'), findsOneWidget);
    expect(find.text('Pure black'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('web-skin-ember')));
    await tester.pumpAndSettle();
    expect(container.read(webSkinProvider).id, 'ember');
    expect(storage.skinId, 'ember');
    // A new visit starts with it.
    final again = ProviderContainer(overrides: [webStorageProvider.overrideWithValue(WebStorage(prefs))]);
    addTearDown(again.dispose);
    expect(again.read(webSkinProvider).id, 'ember');
  });

  testWidgets('the same skins from the ⋮ of the top bar', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final storage = WebStorage(await SharedPreferences.getInstance());
    await tester.pumpWidget(ProviderScope(
      overrides: [webStorageProvider.overrideWithValue(storage)],
      child: const MaterialApp(home: Scaffold(body: WebMoreButton())),
    ));
    await tester.tap(find.byKey(const Key('web-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('web-skin-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('web-skin-ember')));
    await tester.pumpAndSettle();
    expect(storage.skinId, 'ember');
  });
}
