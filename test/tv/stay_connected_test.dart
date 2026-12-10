import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/core/keep_alive.dart';
import 'package:remote_tunes/features/tv/stay_connected.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Keep extends NoKeepAlive {
  bool allowed = false;
  int asked = 0;
  @override
  Future<bool> unrestricted() async => allowed;
  @override
  Future<void> askUnrestricted() async => asked++;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<BuildContext> screen(WidgetTester tester) async {
    late BuildContext context;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (c) {
      context = c;
      return const SizedBox();
    }))));
    return context;
  }

  testWidgets('it is offered once', (tester) async {
    final keep = _Keep();
    final context = await screen(tester);
    var done = offerStayConnected(context, keepAlive: keep);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('stay-allow')));
    await tester.pumpAndSettle();
    await done;
    expect(keep.asked, 1);
    done = offerStayConnected(context, keepAlive: keep);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    await done;
  });

  testWidgets('it is not offered when it is allowed already; Settings says so', (tester) async {
    final keep = _Keep()..allowed = true;
    await offerStayConnected(await screen(tester), keepAlive: keep);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    keep.allowed = false;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StayConnectedTile(keepAlive: keep))));
    await tester.pumpAndSettle();
    expect(find.textContaining('Not allowed'), findsOneWidget);
    await tester.tap(find.byType(StayConnectedTile));
    expect(keep.asked, 1);
  });
}
