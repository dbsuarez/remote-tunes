import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/share/mega_folder.dart';
import 'package:remote_tunes/features/share/mega_record.dart';
import 'package:remote_tunes/features/share/share_files.dart';
import 'package:shared_preferences/shared_preferences.dart';

MegaFile f(String rel, int size, int ts) => (rel: rel, size: size, ts: ts, handle: 'h', key: Uint8List(16), iv: Uint8List(8));
ShareFile s(String rel, int size) => (rel: rel, size: size, modified: 123456789);

void main() {
  test('missing, another size, or replaced in MEGA is fetched; the same size not recorded is the same', () {
    final theirs = [f('DATA/a', 10, 100), f('DATA/b', 10, 100), f('DATA/c', 10, 200), f('DATA/d', 10, 300), f('DATA/e', 10, 400)];
    final mine = {'DATA/b': s('DATA/b', 9), 'DATA/c': s('DATA/c', 10), 'DATA/d': s('DATA/d', 10), 'DATA/e': s('DATA/e', 10)};
    final taken = {'DATA/d': 250, 'DATA/e': 400};
    final view = megaMine(theirs, mine, taken);
    expect(toFetch(megaTheirs(theirs), view, {'DATA'}).map((e) => e.rel), ['DATA/a', 'DATA/b', 'DATA/d']);
    expect(missingByKind(megaTheirs(theirs), view), {'DATA': (files: 3, bytes: 30)});
    expect(megaAdopt(theirs, mine, taken), {'DATA/c': 200});
  });

  test('a built-in sound dropped when it came (recorded as minus its time) is not fetched again, till MEGA has a new one', () {
    final theirs = [f('Sounds/clap.mp3', 10, 100)];
    expect(toFetch(megaTheirs(theirs), megaMine(theirs, {}, {'Sounds/clap.mp3': -100}), {'Sounds'}), isEmpty);
    final replaced = [f('Sounds/clap.mp3', 10, 200)];
    expect(toFetch(megaTheirs(replaced), megaMine(replaced, {}, {'Sounds/clap.mp3': -100}), {'Sounds'}).map((e) => e.rel), ['Sounds/clap.mp3']);
  });

  test('the link and the record are kept; forgetting the link keeps the record', () async {
    SharedPreferences.setMockInitialValues({});
    final link = MegaLink('AbC123xy', Uint8List.fromList(List.generate(16, (i) => i)));
    expect(await keptMegaLink(), isNull);
    await keepMegaLink(link);
    expect((await keptMegaLink())!.text, link.text);
    await megaRecord({'DATA/a': 1});
    await megaRecord({'DATA/b': 2});
    expect(await megaTaken(), {'DATA/a': 1, 'DATA/b': 2});
    await forgetMegaLink();
    expect(await keptMegaLink(), isNull);
    expect(await megaTaken(), {'DATA/a': 1, 'DATA/b': 2});
  });
}
