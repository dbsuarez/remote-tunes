import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/party_rules.dart';
import 'package:remote_tunes/features/karaoke/party_stage.dart' show SongTitleCard;
import 'package:remote_tunes/features/karaoke/party_texts.dart';
import 'package:remote_tunes/features/karaoke/party_texts_screen.dart';

void main() {
  tearDown(() => setPartyTexts(null));

  test('the built-in texts, with the names put in', () {
    expect(partyText('intro_sung_by', {'singer': 'Ann'}), 'Sung by Ann');
    expect(partyText('msg_added', {'count': 3}), '3 songs added to the queue.');
    expect(tierOf(97).title, 'PERFECT');
    expect(tierOf(40).line, 'Practice makes perfect');
  });

  test('the file: key = text; comments, unknown keys and blank texts are left out', () {
    final own = parsePartyTexts('# a note\nintro_sung_by = Kumakanta: {singer}\nnot_a_key = x\nselect_song =\n\n  get_ready=HANDA NA  ');
    expect(own, {'intro_sung_by': 'Kumakanta: {singer}', 'get_ready': 'HANDA NA'});
    setPartyTexts(own);
    expect(partyText('intro_sung_by', {'singer': 'Ann'}), 'Kumakanta: Ann');
    expect(partyText('select_song'), 'Select a Song', reason: 'blank: the built-in text');
  });

  test('the file the app writes reads back the same, every key in it', () {
    final text = partyTextsContent({'tier_perfect': 'GALING!'});
    final back = parsePartyTexts(text);
    expect(back['tier_perfect'], 'GALING!');
    expect(back.length, partyTextDefaults.length);
    setPartyTexts(back);
    expect(tierOf(99).title, 'GALING!');
  });

  test('read only when the file is new or changed', () async {
    final dir = await Directory.systemTemp.createTemp('pt');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/party_texts.txt';
    expect(await loadPartyTexts(path: path), isFalse, reason: 'no file');
    await File(path).writeAsString('get_ready = HANDA NA\n');
    expect(await loadPartyTexts(path: path), isTrue);
    expect(partyText('get_ready'), 'HANDA NA');
    expect(await loadPartyTexts(path: path), isFalse, reason: 'the same file: not read again');
    await File(path).writeAsString('get_ready = READY NA BA?\n');
    expect(await loadPartyTexts(path: path), isTrue);
    expect(partyText('get_ready'), 'READY NA BA?');
    await File(path).delete();
    expect(await loadPartyTexts(path: path), isTrue, reason: 'gone: back to the built-in texts');
    expect(partyText('get_ready'), 'GET READY');
  });

  testWidgets('the song intro shows the owner\'s words', (tester) async {
    setPartyTexts({'intro_sung_by': 'Kumakanta: {singer}'});
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SongTitleCard(title: 'My Way', singer: 'Ann'))));
    expect(find.text('Kumakanta: Ann'), findsWidgets, reason: 'the outline and the fill');
  });

  testWidgets('the Party texts screen: change a text, Save, and the file and the party have it', (tester) async {
    final dir = (await tester.runAsync(() => Directory.systemTemp.createTemp('pt')))!;
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/Texts/party_texts.txt';
    await tester.pumpWidget(MaterialApp(home: PartyTextsScreen(path: path)));
    for (var i = 0; i < 5 && find.byKey(const Key('pt-intro_sung_by')).evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    await tester.enterText(find.byKey(const Key('pt-intro_sung_by')), 'Kumakanta: {singer}');
    await tester.pump();
    expect(find.byKey(const Key('pt-reset-intro_sung_by')), findsOneWidget, reason: 'changed: it can go back');
    await tester.tap(find.byKey(const Key('pt-save')));
    for (var i = 0; i < 40 && find.textContaining('Saved:').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    final saved = (await tester.runAsync(() => File(path).readAsString()))!;
    expect(saved, contains('intro_sung_by = Kumakanta: {singer}'));
    expect(saved, contains('select_song = Select a Song'), reason: 'every key is in the file, to change by hand too');
    expect(partyText('intro_sung_by', {'singer': 'Ann'}), 'Kumakanta: Ann');
    expect(find.textContaining('Saved: 1 of your own'), findsOneWidget);

    await tester.tap(find.byKey(const Key('pt-reset-intro_sung_by')));
    await tester.pump();
    expect(find.text('Sung by {singer}'), findsOneWidget);
  });
}
