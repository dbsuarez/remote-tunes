import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/share/share_files.dart';

ShareFile f(String rel, int size, int modified) => (rel: rel, size: size, modified: modified);

void main() {
  late Directory root;

  setUp(() => root = Directory.systemTemp.createTempSync('share_'));
  tearDown(() => root.deleteSync(recursive: true));

  void put(String rel, int size) => File('${root.path}/$rel')
    ..createSync(recursive: true)
    ..writeAsBytesSync(List.filled(size, 1));

  test('only the nine shared folders, and no half-copied file', () {
    put('DATA/songs.rtpack', 3);
    put('BGV/View/a.mp4', 2);
    put('Sounds/90 to 99.mp3', 1);
    put('Logs/x.txt', 1);
    put('Party photos/p.jpg', 1);
    put('DATA/songs.rtpack.part', 1);
    put('Songbooks/b.pdf', 1);
    final found = shareFilesUnder(root.path);
    expect(found.keys.toSet(), {'DATA/songs.rtpack', 'BGV/View/a.mp4', 'Sounds/90 to 99.mp3'});
    expect(found['DATA/songs.rtpack']!.size, 3);
    expect(found['DATA/songs.rtpack']!.modified, File('${root.path}/DATA/songs.rtpack').statSync().modified.millisecondsSinceEpoch);
  });

  test('the same file: same size and a time less than 2 s apart', () {
    expect(sameFile(f('a', 5, 1000), f('a', 5, 2500)), isTrue);
    expect(sameFile(f('a', 5, 1000), f('a', 6, 1000)), isFalse);
    expect(sameFile(f('a', 5, 1000), f('a', 5, 4000)), isFalse);
  });

  test('what to fetch: missing or changed, of the ticked kinds, the pack list last, never out of the folder', () {
    final theirs = [
      f('DATA/songs.rtidx', 1, 1000),
      f('DATA/songs.rtpack', 10, 1000),
      f('DATA/same.mid', 2, 1000),
      f('DATA/bigger.mid', 3, 1000),
      f('DATA/newer.mid', 2, 9000),
      f('BGV/a.mp4', 5, 1000),
      f('BGP/p.jpg', 1, 1000),
      f('../x', 1, 1000),
      f('/etc/x', 1, 1000),
    ];
    final mine = {
      'DATA/same.mid': f('DATA/same.mid', 2, 1000),
      'DATA/bigger.mid': f('DATA/bigger.mid', 2, 1000),
      'DATA/newer.mid': f('DATA/newer.mid', 2, 1000),
    };
    final got = toFetch(theirs, mine, {'DATA', 'BGV'}).map((e) => e.rel).toList();
    expect(got.toSet(), {'DATA/songs.rtidx', 'DATA/songs.rtpack', 'DATA/bigger.mid', 'DATA/newer.mid', 'BGV/a.mp4'});
    expect(got.last, 'DATA/songs.rtidx');
  });

  test('missing by kind: files and bytes; a kind with all here is up to date', () {
    final theirs = [f('DATA/songs.rtpack', 611, 1000), f('DATA/a.mid', 4, 1000), f('BGP/p.jpg', 7, 1000)];
    final mine = {'DATA/a.mid': f('DATA/a.mid', 4, 1000), 'BGP/p.jpg': f('BGP/p.jpg', 7, 1000)};
    expect(missingByKind(theirs, mine), {'DATA': (files: 1, bytes: 611), 'BGP': (files: 0, bytes: 0)});
    expect(shareKinds.keys.first, 'DATA');
    expect(shareKinds['BGV'], 'Background videos');
  });
}
