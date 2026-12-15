import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/edited_songs.dart';
import 'package:remote_tunes/features/karaoke/karaoke_intake.dart';
import 'package:remote_tunes/features/karaoke/karaoke_shelf.dart';
import 'package:remote_tunes/features/karaoke/pack_capitals.dart';
import 'package:remote_tunes/features/karaoke/midi_file.dart';
import 'package:remote_tunes/features/karaoke/song_pack.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'karaoke_intake_test.dart' show midi;

void main() {
  late Directory dir;
  late String data;
  late String myKarMid;

  setUp(() async {
    // The names as written (the capitals setting has its own test).
    SharedPreferences.setMockInitialValues({packCapitalsKey: false});
    dir = await Directory.systemTemp.createTemp('edited_test');
    final src = Directory('${dir.path}/src')..createSync();
    File('${src.path}/025320 - Patience - Guns N Roses.mid').writeAsBytesSync(midi(title: 'Patience', artist: 'Guns N Roses'));
    File('${src.path}/000145 - Hark - Christmas Song.mid').writeAsBytesSync(midi(title: 'Hark', artist: 'Christmas Song'));
    data = '${dir.path}/DATA';
    await buildSongPack(src, Directory(data));
    myKarMid = '${dir.path}/MyKarMid';
    Directory(myKarMid).createSync();
  });

  tearDown(() async {
    SongPack.current = null;
    await dir.delete(recursive: true);
  });

  Future<ShelfLoad> load() => loadKaraokeShelf(dataFolder: data, packsFolder: '${dir.path}/MyPacks', customFolder: myKarMid);

  test('a song of the pack is copied out as a plain file with its number, and plays instead of the pack\'s once changed', () async {
    await load();
    final pack = SongPack.current!;
    final original = await readSongBytes('pack:025320');
    final path = await copyOutToEdit(pack, 25320, editedDir(myKarMid));
    expect(path.split(RegExp(r'[\\/]')).last, '025320 - Patience - Guns N Roses.kar');
    expect(File(path).readAsBytesSync(), original, reason: 'the same song, readable');
    expect(await copyOutToEdit(pack, 25320, editedDir(myKarMid)), path, reason: 'copied once: the changes are not lost');

    // Changed with an editor: a new title in it.
    final changed = MidiFile.parse(File(path).readAsBytesSync(), fallbackTitle: '').withTags(title: 'Patience (live)', artist: 'GNR');
    File(path).writeAsBytesSync(changed);
    expect(await readSongBytes('pack:025320'), changed);

    // Next time the songs are looked for: played and named from the copy; MyKarMid's sorting leaves it alone.
    final r = await load();
    expect(File(path).existsSync(), isTrue);
    expect(r.notes, isEmpty);
    expect(r.paths, contains('pack:025320'));
    expect(r.custom, isEmpty, reason: 'not a new song of my own');
    expect(SongPack.current!.byNumber(25320)!.label, 'Patience (live) - GNR');
    expect(SongPack.current!.songs.firstWhere((s) => s.number == 25320).title, 'Patience (live)');
    expect(await readSongBytes('pack:025320'), changed);
    expect(SongPack.current!.byNumber(145)!.label, 'Hark - Christmas Song', reason: 'the others are the pack\'s');

    // Back to the pack's version.
    await useThePacksVersion(SongPack.current!, 25320);
    expect(File(path).existsSync(), isFalse);
    expect(SongPack.current!.byNumber(25320)!.label, 'Patience - Guns N Roses');
    expect(await readSongBytes('pack:025320'), original);
  });

  test('a copy that was deleted by hand plays the pack\'s song; files for numbers not in the pack are not used', () async {
    final edited = editedDir(myKarMid)..createSync(recursive: true);
    File('${edited.path}/000145.kar').writeAsBytesSync(midi(title: 'Hark again', artist: ''));
    File('${edited.path}/099999 - Nobody.kar').writeAsBytesSync(midi(title: 'Nobody', artist: ''));
    await load();
    final pack = SongPack.current!;
    expect(pack.edited.keys, [145], reason: 'only the number counts in the name');
    expect(pack.byNumber(145)!.label, 'Hark again');
    expect(File('${edited.path}/099999 - Nobody.kar').existsSync(), isTrue, reason: 'left where it is, not moved to rejected');
    File('${edited.path}/000145.kar').deleteSync();
    expect(MidiFile.parse(await readSongBytes('pack:000145'), fallbackTitle: '').title, 'Hark');
  });

  test('the Edited folder is not sorted like the rest of MyKarMid', () async {
    final edited = editedDir(myKarMid)..createSync(recursive: true);
    File('${edited.path}/025320 - Patience - Guns N Roses.kar').writeAsBytesSync(midi(title: 'Patience', artist: 'Guns N Roses'));
    final r = await sortMyKarMid(Directory(myKarMid), pack: await SongPack.open('$data/$packIndexName'));
    expect((r.rejected, r.added), (0, 0));
    expect(r.songs, isEmpty);
    expect(Directory('$myKarMid/$rejectedFolder').existsSync(), isFalse);
  });
}
