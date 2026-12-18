import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/share/mega_crypto.dart';
import 'package:remote_tunes/features/share/mega_folder.dart';

import 'mega_fake.dart';

void main() {
  final k16 = megaB64Encode(Uint8List.fromList(List.generate(16, (i) => i * 7)));

  test('finds the link in a chat message and in the old form', () {
    final l = MegaLink.find('here: https://mega.nz/folder/AbC123xy#$k16 enjoy')!;
    expect(l.id, 'AbC123xy');
    expect(l.key, List.generate(16, (i) => i * 7));
    expect(l.text, 'https://mega.nz/folder/AbC123xy#$k16');
    expect(MegaLink.find('https://mega.nz/#F!AbC123xy!$k16')!.id, 'AbC123xy');
    expect(MegaLink.find('https://mega.nz/file/AbC123xy#$k16'), isNull);
    expect(MegaLink.find('https://mega.nz/folder/AbC123xy#short'), isNull);
    expect(MegaLink.find(''), isNull);
  });

  test('CTR from the middle of a file gives the same bytes as from its start', () {
    final key = Uint8List.fromList(List.generate(16, (i) => i));
    final iv = Uint8List.fromList(List.generate(8, (i) => 100 + i));
    final plain = List.generate(1000, (i) => i % 251);
    final whole = MegaCtr(key, iv, 0).process(plain);
    expect(MegaCtr(key, iv, 0).process(whole), plain);
    expect(MegaCtr(key, iv, 333).process(whole.sublist(333)), plain.sublist(333));
  });

  group('the list', () {
    late MegaFake fake;
    tearDown(() => fake.close());

    test('root name left out, Score and Applause go to Sounds, other files kept for the filter', () async {
      fake = MegaFake.build({'DATA/a.rtpack': [1, 2, 3], 'Score/drum.mp3': [4], 'Applause/clap.wav': [5, 6], 'notes.txt': [7], 'BGV/View/v.mp4': [8]});
      await fake.serve();
      final r = await fetchMegaFolder(fake.link, api: fake.api);
      final folder = (r as MegaOk<MegaFolder>).value;
      expect(folder.name, 'RemoteTunes');
      expect({for (final f in folder.files) f.rel: f.size},
          {'DATA/a.rtpack': 3, 'Sounds/drum.mp3': 1, 'Sounds/clap.wav': 2, 'notes.txt': 1, 'BGV/View/v.mp4': 1});
      expect(folder.files.first.ts, 1700000000);
      expect(folder.files.first.handle, fake.handleOf['DATA/a.rtpack']);
    });

    test('reads files added after sharing (several keys on a node)', () async {
      fake = MegaFake.build({'DATA/a.rtpack': [1, 2, 3], 'Sounds/x.mp3': [4]}, addedLater: true);
      await fake.serve();
      final folder = ((await fetchMegaFolder(fake.link, api: fake.api)) as MegaOk<MegaFolder>).value;
      expect(folder.files.map((f) => f.rel).toSet(), {'DATA/a.rtpack', 'Sounds/x.mp3'});
    });

    test('a removed folder is gone; a wrong key reads nothing; nobody there is offline', () async {
      fake = MegaFake.build({'DATA/a.rtpack': [1]});
      await fake.serve();
      fake.gone = true;
      expect(await fetchMegaFolder(fake.link, api: fake.api), isA<MegaGone>());
      fake.gone = false;
      expect(await fetchMegaFolder(MegaLink(MegaFake.folderId, Uint8List(16)), api: fake.api), isA<MegaGone>());
      final api = fake.api;
      await fake.close();
      expect(await fetchMegaFolder(fake.link, api: api), isA<MegaOffline>());
    });
  });
}
