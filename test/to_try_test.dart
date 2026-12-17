import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/to_try/to_try.dart';
import 'package:remote_tunes/features/to_try/to_try_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    toTryShown.value = false;
    toTryMarks.value = const {};
    resetToTryList();
  });

  test('the list in the app reads whole: three groups, every item with what to do, what to see and its version, no id twice', () {
    final groups = parseToTry(File('assets/to_try.md').readAsStringSync());
    expect(groups.map((g) => g.key), ['tv', 'phone', 'guests']);
    expect(groups.first.title, 'On the TV');
    final items = groups.expand((g) => g.items).toList();
    expect(items.length, greaterThan(20));
    expect(items.map((i) => i.id).toSet().length, items.length);
    for (final i in items) {
      expect(i.doThis, isNotEmpty, reason: i.id);
      expect(i.see, isNotEmpty, reason: i.id);
      expect(i.version, matches(RegExp(r'^1\.0\.\d+$')), reason: i.id);
    }
    expect(items.first.id, 'tv-sound');
  });

  test('a Do or See line can go on to the next lines; notes before the first group are left out', () {
    final groups = parseToTry('# To try\n\nSome notes.\n\n## a — Group A\n\n### one · 1.0.1\nDo: first\nline two\nSee: it\nworks\n\n### two\nDo: x\nSee: y\n');
    expect(groups, hasLength(1));
    final [one, two] = groups.single.items;
    expect(one.doThis, 'first line two');
    expect(one.see, 'it works');
    expect(two.version, '');
  });

  test('marks are kept on the device; Doesn\'t work still counts as to try; the results read plainly', () async {
    final groups = parseToTry('## tv — On the TV\n### a · 1.0.1\nDo: x\nSee: y\n### b · 1.0.2\nDo: x\nSee: y\n### c · 1.0.3\nDo: x\nSee: y\n');
    expect(toTryLeft(groups, toTryMarks.value), 3);
    expect(toTryResults(groups, toTryMarks.value), 'To try results:\nnothing marked yet');
    await markToTry('a', const TryNote(TryMark.works));
    await markToTry('b', const TryNote(TryMark.broken, 'still crackles at 2048'));
    expect(toTryLeft(groups, toTryMarks.value), 2);
    expect(toTryResults(groups, toTryMarks.value, device: 'Mi Box'),
        "To try results (Mi Box):\n\nOn the TV:\n- a (1.0.1): works\n- b (1.0.2): DOESN'T WORK — still crackles at 2048");
    await setToTryShown(true);
    toTryMarks.value = const {};
    toTryShown.value = false;
    await loadToTry();
    expect(toTryShown.value, isTrue);
    expect(toTryMarks.value['b']!.note, 'still crackles at 2048');
    await markToTry('a', null);
    expect(toTryMarks.value.containsKey('a'), isFalse);
  });

  group('the page', () {
    const text = '## tv — On the TV\n### tv-sound · 1.0.154\nDo: Press Try it.\nSee: No crackle.\n### tv-ring · 1.0.118\nDo: Sing a long break.\nSee: The ring.\n'
        '## phone — On the phone\n### phone-pip · 1.0.152\nDo: Press Home.\nSee: The small window.\n';

    Future<void> open(WidgetTester tester, {bool tv = false}) async {
      await tester.binding.setSurfaceSize(tv ? const Size(1920, 1600) : const Size(500, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(home: ToTryScreen(tv: tv, bundle: _Bundle(text))));
      await tester.pumpAndSettle();
    }

    testWidgets('hidden at first: Show the list shows it (the TV\'s party menu has it always)', (tester) async {
      await open(tester, tv: true);
      expect(find.text('Press Try it.'), findsNothing);
      await tester.tap(find.byKey(const Key('try-show')));
      await tester.pumpAndSettle();
      expect(toTryShown.value, isTrue);
      expect(find.text('Press Try it.'), findsOneWidget);
      expect(find.text('3 to try. Mark each one; Doesn\'t work lets you say what happened.'), findsOneWidget);
    });

    testWidgets('Works moves an item to Done, pressed again it comes back; Doesn\'t work keeps a note; Copy results', (tester) async {
      toTryShown.value = true;
      await open(tester);
      await tester.tap(find.byKey(const Key('try-tv-ring-works')));
      await tester.pumpAndSettle();
      expect(toTryMarks.value['tv-ring']!.mark, TryMark.works);
      expect(find.text('Done'), findsOneWidget);
      expect(find.byKey(const Key('try-left')), findsOneWidget);
      expect(find.text('2 to try. Mark each one; Doesn\'t work lets you say what happened.'), findsOneWidget);
      await tester.tap(find.byKey(const Key('try-tv-ring-works')));
      await tester.pumpAndSettle();
      expect(toTryMarks.value.containsKey('tv-ring'), isFalse);
      expect(find.text('Done'), findsNothing);

      await tester.tap(find.byKey(const Key('try-tv-sound-broken')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('try-note')), 'crackles at 2048');
      await tester.tap(find.byKey(const Key('try-note-ok')));
      await tester.pumpAndSettle();
      expect(toTryMarks.value['tv-sound']!.note, 'crackles at 2048');
      expect(find.text('Note: crackles at 2048'), findsOneWidget);

      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
        return null;
      });
      await tester.tap(find.byKey(const Key('try-copy')));
      await tester.pumpAndSettle();
      expect(copied, contains("tv-sound (1.0.154): DOESN'T WORK — crackles at 2048"));
      expect(find.text('Copied. Paste it in the chat.'), findsOneWidget);
    });

    testWidgets('on the TV its own group comes first and there is no Copy (the marks go in its saved log)', (tester) async {
      toTryShown.value = true;
      await open(tester, tv: true);
      expect(find.byKey(const Key('try-copy')), findsNothing);
      expect(tester.getTopLeft(find.text('On the TV')).dy, lessThan(tester.getTopLeft(find.text('On the phone')).dy));
    });
  });
}

class _Bundle extends CachingAssetBundle {
  _Bundle(this.text);

  final String text;

  @override
  Future<ByteData> load(String key) async => ByteData.sublistView(Uint8List.fromList(text.codeUnits));

  @override
  Future<String> loadString(String key, {bool cache = true}) async => text;
}
