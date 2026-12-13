import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_tags.dart';
import 'package:remote_tunes/features/karaoke/midi_file.dart';

import 'midi_file_test.dart' show smf;

void main() {
  testWidgets('the window shows what the file says, and Save writes the new title and artist into the file', (tester) async {
    final original = smf(metas: [(0, 1, '@TOld title'), (0, 1, '@TOld artist'), for (var i = 0; i < 8; i++) (100 + i * 10, 5, 'la ')]);
    Uint8List? written;
    String? writtenTo;
    var changed = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => changed = await editKaraokeTags(context, '/s/a.kar', read: (_) async => original, write: (p, b) async {
              writtenTo = p;
              written = b;
            }),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byKey(const Key('tags-title'))).controller!.text, 'Old title');
    expect(tester.widget<TextField>(find.byKey(const Key('tags-artist'))).controller!.text, 'Old artist');
    await tester.enterText(find.byKey(const Key('tags-title')), 'New title');
    await tester.enterText(find.byKey(const Key('tags-artist')), 'New artist');
    await tester.tap(find.byKey(const Key('tags-save')));
    await tester.pumpAndSettle();
    expect(changed, isTrue);
    expect(writtenTo, '/s/a.kar');
    final f = MidiFile.parse(written!);
    expect(f.title, 'New title');
    expect(f.artist, 'New artist');
    expect(find.text('Saved in the file.'), findsOneWidget);
  });

  testWidgets('cancel writes nothing; a file that cannot be read says so', (tester) async {
    var wrote = false;
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    }))));
    Future<bool> run(Future<Uint8List> Function(String) read) => editKaraokeTags(ctx, '/s/a.kar', read: read, write: (_, __) async => wrote = true);
    var done = run((_) async => smf(metas: [for (var i = 0; i < 8; i++) (i * 10, 5, 'la ')]));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(await done, isFalse);
    expect(wrote, isFalse);
    done = run((_) async => Uint8List.fromList([1, 2, 3]));
    await tester.pumpAndSettle();
    expect(await done, isFalse);
    expect(find.textContaining('This file could not be read'), findsOneWidget);
  });
}
