import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_reservations.dart';
import 'package:remote_tunes/features/karaoke/party_rules.dart';
import 'package:remote_tunes/features/karaoke/party_settings.dart';
import 'package:remote_tunes/features/karaoke/karaoke_session.dart';
import 'package:remote_tunes/features/karaoke/melody_memory.dart' show evenLoudness, setEvenLoudness;
import 'package:remote_tunes/features/karaoke/midi_file.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'karaoke_session_test.dart' show FakeKaraokeEngine;

/// A song of 40 notes on channel 1 struck at [velocity], with the channel's volume (CC7) and expression (CC11) set first.
/// [drums] adds as many drum hits on channel 10, at [drumVelocity].
Uint8List loudSong({int velocity = 90, int volume = 100, int expression = 127, bool drums = false, int drumVelocity = 100}) {
  final body = <int>[
    0, 0xB1, 7, volume,
    0, 0xB1, 11, expression,
    0, 0xFF, 0x05, 2, ...'la'.codeUnits,
  ];
  for (var n = 0; n < 40; n++) {
    body.addAll([0x60, 0x91, 60, velocity]);
    if (drums) body.addAll([0, 0x99, 36, drumVelocity]);
    body.addAll([0x60, 0x81, 60, 0]);
  }
  body.addAll([0, 0xFF, 0x2F, 0]);
  return Uint8List.fromList([
    ...'MThd'.codeUnits, 0, 0, 0, 6, 0, 0, 0, 1, 0, 96,
    ...'MTrk'.codeUnits, (body.length >> 24) & 255, (body.length >> 16) & 255, (body.length >> 8) & 255, body.length & 255, ...body,
  ]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a song written at the usual loudness is left as it is', () {
    final f = MidiFile.parse(loudSong(), fallbackTitle: 'x');
    expect(f.loudness, closeTo(0.31, 0.02));
    expect(f.evenGain, 1.0);
  });

  test('a song written loud (notes struck hard, channel at full) is turned down to the usual loudness', () {
    final f = MidiFile.parse(loudSong(velocity: 127, volume: 127), fallbackTitle: 'x');
    expect(f.loudness, closeTo(1.0, 0.01));
    expect(f.evenGain, closeTo((MidiFile.usualLoudness / f.loudness).clamp(MidiFile.leastGain, 1.0), 0.01));
    expect(f.evenGain, lessThan(1));
    expect(f.evenGain, greaterThanOrEqualTo(MidiFile.leastGain));
  });

  test('a little louder than usual is left alone; never turned up; never down past the least', () {
    expect(MidiFile.parse(loudSong(velocity: 94), fallbackTitle: 'x').evenGain, 1.0);
    expect(MidiFile.parse(loudSong(velocity: 40), fallbackTitle: 'x').evenGain, 1.0, reason: 'quiet songs are not made louder');
    final hard = MidiFile.parse(loudSong(velocity: 127, volume: 127, drums: true, drumVelocity: 127), fallbackTitle: 'x');
    expect(hard.evenGain, greaterThanOrEqualTo(MidiFile.leastGain));
  });

  test('the channel volume and expression count: hard notes on a channel turned down are not loud', () {
    final f = MidiFile.parse(loudSong(velocity: 127, volume: 70, expression: 100), fallbackTitle: 'x');
    expect(f.evenGain, 1.0);
  });

  group('the session', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('plays a loud song quieter (the volume set stays as it is); with the setting off, as written', () async {
      final loud = MidiFile.parse(loudSong(velocity: 127, volume: 127), fallbackTitle: 'x');
      var engine = FakeKaraokeEngine();
      var s = KaraokeSession(engine: engine, file: loud);
      await s.start(SoundfontChoice.bundled);
      final even = KaraokeSession.gainOf(0.5) * loud.evenGain;
      expect(engine.calls.where((c) => c.startsWith('gain')).last, 'gain ${even.toStringAsFixed(1)}');
      await s.setVolume(0.6);
      expect(engine.calls.last, 'gain ${(KaraokeSession.gainOf(0.6) * loud.evenGain).toStringAsFixed(1)}');
      expect(s.volume, 0.6);
      s.dispose();

      await setEvenLoudness(false);
      engine = FakeKaraokeEngine();
      s = KaraokeSession(engine: engine, file: loud);
      await s.start(SoundfontChoice.bundled);
      // At the volume kept from before (60 %), as written.
      expect(engine.calls.where((c) => c.startsWith('gain')).last, 'gain 2.4');
      s.dispose();
    });
  });

  testWidgets('Karaoke settings > Sound: Even out the loudness, on at first, kept when turned off', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(onPressed: () => showPartySettings(context, PartyRules(reservations: KaraokeReservations())), child: const Text('go')),
      ),
    ));
    await tester.tap(find.text('go'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('st-sound')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('st-sound')));
    await tester.pump();
    final tile = find.byKey(const Key('ks-even'));
    await tester.ensureVisible(tile);
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);
    await tester.tap(tile);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(await tester.runAsync(evenLoudness), isFalse);
  });
}
