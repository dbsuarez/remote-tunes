import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_reservations.dart';
import 'package:remote_tunes/features/karaoke/machine_numbers.dart';
import 'package:remote_tunes/features/karaoke/party_rules.dart';
import 'package:remote_tunes/features/karaoke/party_server.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _file = '﻿name,Reyna\r\n3416,2106\r\n7534,107662\r\n9999,2106\r\nbad line\r\n3416,5\r\n,7\r\n';

void main() {
  tearDown(() => MachineNumbers.current = null);

  test('a numbers file: their number to ours and back, the first line wins, bad lines are skipped', () {
    final m = MachineNumbers.parse(_file)!;
    expect(m.name, 'Reyna');
    expect(m.length, 3);
    expect(m.ourOf(3416), 2106, reason: 'the second 3416 line is not taken');
    expect(m.ourOf(1), isNull);
    expect(m.theirsOf(2106), [3416, 9999]);
    expect(m.theirsOf(5), isEmpty);
    expect(m.labelOf(2106), 'Reyna 3416, 9999');
    expect(m.labelOf(107662), 'Reyna 7534');
    expect(m.labelOf(1), isNull);
  });

  test('not a numbers file', () {
    expect(MachineNumbers.parse(''), isNull);
    expect(MachineNumbers.parse('3416,2106\n'), isNull, reason: 'no name line');
    expect(MachineNumbers.parse('name,Reyna\n'), isNull, reason: 'no numbers');
    expect(MachineNumbers.parse('name,\n1,2\n'), isNull, reason: 'no name');
  });

  test('reads the file, and none is no numbers', () async {
    final dir = await Directory.systemTemp.createTemp('rt-machine');
    addTearDown(() => dir.delete(recursive: true));
    expect(await MachineNumbers.load('${dir.path}/$machineNumbersName'), isNull);
    await File('${dir.path}/$machineNumbersName').writeAsString(_file);
    expect((await MachineNumbers.load('${dir.path}/$machineNumbersName'))!.ourOf(7534), 107662);
  });

  test('what a typed number means and how a number is shown, with the setting on and off', () {
    expect(ourNumberFor(3416, machine: true), 3416, reason: 'no numbers file: ours');
    MachineNumbers.current = MachineNumbers.parse(_file);
    expect(ourNumberFor(3416, machine: false), 3416);
    expect(ourNumberFor(3416, machine: true), 2106);
    expect(ourNumberFor(1, machine: true), -1, reason: 'a number they do not have is no song');
    expect(shownNumber(2106, machine: false), '002106');
    expect(shownNumber(2106, machine: true), '3416');
    expect(shownNumber(5, machine: true), '—', reason: 'a song without their number has nothing to type');
    expect(shownNumber(0, machine: true), 'YouTube');
  });

  test('on from a fresh install (it only counts where a numbers file is), and kept when turned off', () async {
    SharedPreferences.setMockInitialValues({});
    final rules = PartyRules(reservations: KaraokeReservations());
    await rules.load();
    expect(rules.machineNumbers, isTrue);
    rules.machineNumbers = false;
    rules.changed();
    await rules.save();
    final again = PartyRules(reservations: KaraokeReservations());
    await again.load();
    expect(again.machineNumbers, isFalse);
  });

  test('the guests\' search gives the other machine\'s number with a song', () async {
    SharedPreferences.setMockInitialValues({});
    MachineNumbers.current = MachineNumbers.parse(_file);
    final rules = PartyRules(reservations: KaraokeReservations())..machineNumbers = false;
    const songs = [
      PartySong(number: 2106, title: '(Everything I Do) I Do It for You', artist: 'Bryan Adams', path: 'pack:002106'),
      PartySong(number: 5, title: 'Song Five', artist: '', path: 'pack:000005'),
    ];
    final server = PartyServer(
      reservations: rules.reservations,
      rules: rules,
      search: (_, __) => songs,
      byNumber: (n) => songs.where((s) => s.number == n).firstOrNull,
      nowPlaying: () => null,
      addressesOf: () async => ['192.168.1.20'],
      random: Random(1),
    );
    await server.start(wanted: 0);
    final client = HttpClient();
    addTearDown(() {
      client.close(force: true);
      server.dispose();
    });
    Future<Map<String, dynamic>> call(String path, {Map<String, dynamic>? body}) async {
      final sep = path.contains('?') ? '&' : '?';
      final uri = Uri.parse('http://127.0.0.1:${server.port}/api/$path${sep}r=${server.room}');
      final req = body == null ? await client.getUrl(uri) : await client.postUrl(uri);
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(body));
      }
      final res = await req.close();
      return jsonDecode(await res.transform(utf8.decoder).join()) as Map<String, dynamic>;
    }

    final token = (await call('join', body: {'name': 'Ana'}))['token'] as String;
    final found = (await call('songs?q=x&token=$token'))['songs'] as List;
    expect(found[0], {'number': 2106, 'title': '(Everything I Do) I Do It for You', 'artist': 'Bryan Adams', 'alt': 'Reyna 3416, 9999'});
    expect(found[1], {'number': 5, 'title': 'Song Five', 'artist': ''});

    // With the keypads on Reyna numbers, guests see the Reyna number in place of ours (a song without one keeps ours).
    rules.machineNumbers = true;
    final now = (await call('songs?q=x&token=$token'))['songs'] as List;
    expect(now[0]['shown'], '3416');
    expect(now[1]['shown'], '—', reason: 'no Reyna number: nothing to type, found by its title');
    final match = await call('savedmatch', body: {
      'token': token,
      'songs': [
        {'number': 2106, 'title': '(Everything I Do) I Do It for You', 'artist': 'Bryan Adams'},
        {'number': 5, 'title': 'Song Five', 'artist': ''},
      ],
    });
    expect(match['numbers'], [2106, 5]);
    expect(match['shown'], ['3416', '—']);
  });
}
