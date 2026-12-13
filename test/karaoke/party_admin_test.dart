import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/party_admin.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PartyAdmin.kiosk = false;
    PartyAdmin.iconsHidden = false;
    PartyAdmin.endNeedsPassword = false;
  });

  test('the password is kept only as a salted hash, and checked against it', () async {
    expect(await PartyAdmin.hasPassword(), isFalse);
    expect(await PartyAdmin.check('anything'), isFalse, reason: 'none chosen yet');
    await PartyAdmin.setPassword('Secret12');
    expect(await PartyAdmin.hasPassword(), isTrue);
    expect(await PartyAdmin.check('Secret12'), isTrue);
    expect(await PartyAdmin.check('secret12'), isFalse);
    expect(await PartyAdmin.check(''), isFalse);
    final p = await SharedPreferences.getInstance();
    final kept = [for (final k in p.getKeys()) '${p.get(k)}'].join(' ');
    expect(kept, isNot(contains('Secret12')));
    // The same password chosen again is kept differently (a new salt).
    final before = p.getString('admin_hash');
    await PartyAdmin.setPassword('Secret12');
    expect(p.getString('admin_hash'), isNot(before));
    expect(await PartyAdmin.check('Secret12'), isTrue);
  });

  test('Karaoke only and the hidden icons are kept, off at first; hiding asks Android', () async {
    final asked = <bool>[];
    PartyAdmin.setIconsHidden = (h) async => asked.add(h);
    await PartyAdmin.load();
    expect([PartyAdmin.kiosk, PartyAdmin.iconsHidden, PartyAdmin.endNeedsPassword], [false, false, false]);
    expect(PartyAdmin.guardsEnd, isFalse);
    await PartyAdmin.setEndNeedsPassword(true);
    expect(PartyAdmin.guardsEnd, isFalse, reason: 'only with Karaoke only');
    await PartyAdmin.setKiosk(true);
    await PartyAdmin.setHidden(true);
    expect(asked, [true]);
    PartyAdmin.kiosk = false;
    PartyAdmin.iconsHidden = false;
    await PartyAdmin.load();
    expect([PartyAdmin.kiosk, PartyAdmin.iconsHidden, PartyAdmin.endNeedsPassword], [true, true, true]);
    expect(PartyAdmin.guardsEnd, isTrue);
    await PartyAdmin.setHidden(false);
    expect(asked, [true, false]);
  });

  testWidgets('the admin puts an icon back on the home screen (Android asks first); not while the icons are hidden', (tester) async {
    final pinned = <String>[];
    PartyAdmin.pinIcon = (which) async {
      pinned.add(which);
      return true;
    };
    await PartyAdmin.setPassword('Secret12');
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Builder(builder: (context) => TextButton(onPressed: () => showPartyAdmin(context), child: const Text('open')))),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('admin-password')), 'Secret12');
    await tester.tap(find.byKey(const Key('admin-ok')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('admin-pin')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('admin-pin-ambience')));
    await tester.pumpAndSettle();
    expect(pinned, ['ambience']);
    expect(find.textContaining('tap Add'), findsOneWidget);
    // Hidden icons cannot be put on the home screen: the button is not there.
    PartyAdmin.setIconsHidden = (_) async {};
    await tester.tap(find.byKey(const Key('admin-hide')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('admin-pin')), findsNothing);
  });
}
