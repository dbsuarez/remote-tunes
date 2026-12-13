import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/party_admin.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PartyAdmin.kiosk = false;
    PartyAdmin.iconsHidden = false;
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
    expect([PartyAdmin.kiosk, PartyAdmin.iconsHidden], [false, false]);
    await PartyAdmin.setKiosk(true);
    await PartyAdmin.setHidden(true);
    expect(asked, [true]);
    PartyAdmin.kiosk = false;
    PartyAdmin.iconsHidden = false;
    await PartyAdmin.load();
    expect([PartyAdmin.kiosk, PartyAdmin.iconsHidden], [true, true]);
    await PartyAdmin.setHidden(false);
    expect(asked, [true, false]);
  });
}
