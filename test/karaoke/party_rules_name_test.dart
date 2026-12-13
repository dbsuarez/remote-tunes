import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_reservations.dart';
import 'package:remote_tunes/features/karaoke/party_rules.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('a party with its own default name keeps it when none was saved, and a saved name wins', () async {
    SharedPreferences.setMockInitialValues({});
    final r = PartyRules(reservations: KaraokeReservations(), nameDefault: 'Aaliyah-oke');
    expect(r.partyName, 'Aaliyah-oke');
    await r.load();
    expect(r.partyName, 'Aaliyah-oke');
    SharedPreferences.setMockInitialValues({'party_name': 'Family Night'});
    await r.load();
    expect(r.partyName, 'Family Night');
    expect(PartyRules(reservations: KaraokeReservations()).partyName, 'Karaoke');
  });
}
