import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/core/pip.dart';
import 'package:remote_tunes/features/karaoke/karaoke_player.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../karaoke/karaoke_practice_test.dart' show FakeRecorder;
import '../karaoke/karaoke_session_test.dart' show FakeKaraokeEngine, song;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <MethodCall>[];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('remotetunes/pip'), (call) async {
      calls.add(call);
      return call.method == 'enter' ? true : null;
    });
    Pip.fake(available: true);
  });

  tearDown(() => Pip.fake(available: false));

  test('the newest screen asking wins; Home shrinks it only in the automatic choice; the shape goes along', () async {
    final a = Object(), b = Object();
    await Pip.want(a);
    await Pip.want(b, shape: const Size(800, 360));
    expect(Pip.wanted(b), isTrue);
    expect(Pip.wanted(a), isFalse);
    expect(calls.last.arguments, {'auto': true, 'w': 80000, 'h': 36000});
    await Pip.setMode(PipMode.button);
    expect((calls.last.arguments as Map)['auto'], isFalse);
    expect((await SharedPreferences.getInstance()).getString(pipModeKey), 'button');
    await Pip.setMode(PipMode.auto);
    await Pip.release(b);
    expect(Pip.wanted(a), isTrue);
    expect(calls.last.arguments, {'auto': true, 'w': 1600, 'h': 900});
    await Pip.release(a);
    expect((calls.last.arguments as Map)['auto'], isFalse);
    expect(await Pip.enter(), isTrue);
  });

  testWidgets('PipScaled: drawn as it is while off; in the window laid out at the screen size it had and shrunk', (tester) async {
    Size? seen;
    var on = false;
    tester.view.physicalSize = const Size(800, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late StateSetter set;
    await tester.pumpWidget(MaterialApp(
      home: StatefulBuilder(builder: (context, s) {
        set = s;
        return PipScaled(on: on, child: Builder(builder: (context) {
          seen = MediaQuery.sizeOf(context);
          return const SizedBox.expand(key: Key('inside'));
        }));
      }),
    ));
    final inside = find.byKey(const Key('inside'));
    final element = tester.element(inside);
    expect(tester.getSize(inside), const Size(800, 400));
    tester.view.physicalSize = const Size(240, 135);
    set(() => on = true);
    await tester.pump();
    // The same widget below (a video there goes on), laid out at the size it had, then shrunk into the small window.
    expect(tester.element(inside), same(element));
    expect(seen, const Size(800, 400));
    expect(tester.getRect(inside).width, closeTo(240, 0.5));
  });

  testWidgets('the karaoke screen: the small-window button; in the window only the background and the two lines', (tester) async {
    final engine = FakeKaraokeEngine();
    await tester.pumpWidget(MaterialApp(
      home: KaraokePlayerScreen(path: '/songs/My_Song.mid', engine: engine, store: SoundfontStore(folder: () async => throw UnimplementedError()), bytes: song().bytes, recorder: FakeRecorder()),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('pip-button')), findsOneWidget);
    await tester.tap(find.byKey(const Key('pip-button')));
    await tester.pump();
    expect(calls.map((c) => c.method), contains('enter'));
    Pip.showing.value = true;
    await tester.pump();
    expect(find.byKey(const Key('karaoke-pip')), findsOneWidget);
    expect(find.byKey(const Key('karaoke-practice')), findsNothing);
    Pip.showing.value = false;
    await tester.pump();
    expect(find.byKey(const Key('karaoke-pip')), findsNothing);
    expect(find.byKey(const Key('karaoke-practice')), findsOneWidget);
    // The owner turned it off: no button.
    await Pip.setMode(PipMode.off);
    await tester.pump();
    expect(find.byKey(const Key('pip-button')), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
