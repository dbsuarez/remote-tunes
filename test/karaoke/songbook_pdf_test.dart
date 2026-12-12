import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/machine_numbers.dart';
import 'package:remote_tunes/features/karaoke/party_server.dart';
import 'package:remote_tunes/features/karaoke/songbook_pdf.dart';
import 'package:remote_tunes/features/karaoke/songbook_sheet.dart';

const _songs = <BookSong>[
  (number: 3, title: 'Waterloo', artist: 'ABBA'),
  (number: 1, title: 'Élan', artist: 'Nightwish'),
  (number: 2, title: '(Sittin’ On) The Dock', artist: 'Otis Redding'),
  (number: 4, title: '99 Luftballons', artist: 'Nena'),
  (number: 5, title: 'My own', artist: ''),
];

void main() {
  test('the songs come in order, under their letter', () {
    expect(bookSongs(_songs).map((s) => s.number), [4, 1, 5, 2, 3]);
    expect(bookSongs(_songs, order: BookOrder.artist).map((s) => s.number), [3, 4, 1, 2, 5], reason: 'no artist: last');
    expect(bookSongs(_songs, letter: 'E').single.number, 1);
    expect(bookSongs(_songs, letter: '#').single.number, 4);
    expect(bookSongs(_songs, order: BookOrder.artist, letter: 'N').map((s) => s.number), [4, 1]);
    expect(bookSongs(_songs, artist: 'redd').single.number, 2);
  });

  test('the book is a PDF whose table of parts is right, with a page for every so many songs', () {
    final many = bookSongs([for (var i = 1; i <= 2000; i++) (number: i, title: 'Song ${String.fromCharCode(65 + i % 26)} (number) $i', artist: 'Singer \\ ${i % 40} 日本')]);
    final book = songbookPdf(many, name: 'Ana & Ben (2026)');
    final text = latin1.decode(book.bytes);
    expect(text, startsWith('%PDF-1.4'));
    expect(text.trimRight(), endsWith('%%EOF'));
    expect(text, contains('/Count ${book.pages} /Kids'));
    expect(text, contains(r'/Title (Ana & Ben \(2026\))'));
    final table = int.parse(RegExp(r'startxref\n(\d+)').firstMatch(text)!.group(1)!);
    expect(text.substring(table, table + 4), 'xref');
    var n = 0;
    for (final m in RegExp(r'^(\d{10}) 00000 n $', multiLine: true).allMatches(text.substring(table))) {
      n++;
      expect(text.substring(int.parse(m.group(1)!)), startsWith('$n 0 obj'));
    }
    expect(n, greaterThan(book.pages * 2));
    // What is told before it is made is near what it is.
    expect(bookPages(2000), inInclusiveRange(book.pages * 0.6, book.pages * 1.6));
  });

  test('every song is on the pages, also one with a name far too long', () {
    final book = songbookPdf([..._songs, (number: 77, title: 'x' * 500, artist: 'y ' * 300)], name: 'B');
    final raw = book.bytes, text = latin1.decode(raw);
    final pages = StringBuffer();
    for (final m in RegExp(r'/Length (\d+) /Filter /FlateDecode >>\nstream\n').allMatches(text)) {
      pages.write(latin1.decode(zlib.decode(raw.sublist(m.end, m.end + int.parse(m.group(1)!)))));
    }
    for (final s in [1, 2, 3, 4, 5, 77]) {
      expect(pages.toString(), contains('($s) Tj'));
    }
    expect(pages.toString(), contains('Waterloo'));
    expect(pages.toString(), contains(r'\(Sittin'));
  });

  test('an own file has its artist in its name', () {
    expect(bookSongOf(const PartySong(number: 9, title: 'Hello - Adele', artist: '', path: 'x')), (number: 9, title: 'Hello', artist: 'Adele'));
  });

  testWidgets('the dialog: what is chosen is counted, made and saved', (tester) async {
    (String, String, int)? saved;
    List<BookSong>? made;
    await tester.pumpWidget(MaterialApp(
      home: SongbookDialog(
        songs: _songs,
        partyName: 'A/B',
        folder: '/storage/emulated/0/RemoteTunes/Songbooks',
        make: (songs, name, order) async {
          made = songs;
          return (bytes: Uint8List(3), pages: 1);
        },
        save: (folder, name, bytes) async {
          saved = (folder, name, bytes.length);
          return '$folder/$name';
        },
      ),
    ));
    expect(find.text('5 songs, about 1 page (A4).'), findsOneWidget);
    await tester.tap(find.byKey(const Key('book-which-artist')));
    await tester.pump();
    expect(find.text('Type an artist.'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const Key('book-make'))).onPressed, isNull);
    await tester.enterText(find.byKey(const Key('book-artist')), 'abba');
    await tester.pump();
    await tester.tap(find.byKey(const Key('book-make')));
    await tester.pumpAndSettle();
    expect(made!.single.number, 3);
    expect(saved, ('/storage/emulated/0/RemoteTunes/Songbooks', 'A B Songbook (by title, abba).pdf', 3));
    expect(find.byKey(const Key('book-done')), findsOneWidget);
    expect(find.textContaining('RemoteTunes/Songbooks'), findsOneWidget);
  });

  testWidgets('the book can have the Reyna numbers: only the songs that have one, under it', (tester) async {
    MachineNumbers.current = MachineNumbers.parse('name,Reyna\n3416,3\n17519,1\n9999,1\n');
    addTearDown(() => MachineNumbers.current = null);
    expect(withMachineNumbers(_songs, MachineNumbers.current!), [
      (number: 3416, title: 'Waterloo', artist: 'ABBA'),
      (number: 9999, title: 'Élan', artist: 'Nightwish'),
    ], reason: 'Élan has two Reyna numbers: the smaller; the songs without one are left out');
    (String, List<BookSong>)? made;
    await tester.pumpWidget(MaterialApp(
      home: SongbookDialog(
        songs: _songs,
        partyName: 'Party',
        machineFirst: true,
        make: (songs, name, order) async {
          made = (name, songs);
          return (bytes: Uint8List(3), pages: 1);
        },
        save: (folder, name, bytes) async => '$folder/$name',
      ),
    ));
    expect(find.text('2 songs, about 1 page (A4).'), findsOneWidget, reason: 'it starts on Reyna, as the keypads are');
    expect(find.byKey(const Key('book-numbers-help')), findsOneWidget);
    await tester.tap(find.byKey(const Key('book-numbers-ours')));
    await tester.pump();
    expect(find.text('5 songs, about 1 page (A4).'), findsOneWidget);
    await tester.tap(find.byKey(const Key('book-numbers-theirs')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('book-make')));
    await tester.pumpAndSettle();
    expect(made!.$2.map((s) => s.number), [9999, 3416], reason: 'Élan, then Waterloo');
    expect(find.textContaining('Party Songbook (by title, Reyna numbers).pdf'), findsOneWidget);
  });

  testWidgets('no Reyna numbers: no choice of numbers', (tester) async {
    await tester.pumpWidget(MaterialApp(home: SongbookDialog(songs: _songs, machineFirst: true)));
    expect(find.byKey(const Key('book-numbers-theirs')), findsNothing);
    expect(find.text('5 songs, about 1 page (A4).'), findsOneWidget);
  });

  testWidgets('the dialog says so when the book cannot be saved', (tester) async {
    await tester.pumpWidget(MaterialApp(home: SongbookDialog(songs: _songs, make: (_, __, ___) async => (bytes: Uint8List(1), pages: 1), save: (_, __, ___) async => throw const FileSystemException('full'))));
    await tester.tap(find.byKey(const Key('book-make')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('book-problem')), findsOneWidget);
  });
}
