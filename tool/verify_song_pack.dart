// Opens a built pack and reads songs back: dart run tool/verify_song_pack.dart <folder with songs.rtidx>
import 'dart:io';
import 'dart:math';

import 'package:remote_tunes/features/karaoke/midi_file.dart';
import 'package:remote_tunes/features/karaoke/song_pack.dart';

Future<void> main(List<String> args) async {
  final pack = await SongPack.open('${args.single}${Platform.pathSeparator}songs.rtidx');
  final nums = pack.songs.map((s) => s.number).toList()..sort();
  stdout.writeln('${pack.songs.length} songs, numbers ${nums.first}..${nums.last}, ${nums.toSet().length} distinct');
  final rnd = Random(7);
  var bad = 0;
  var noWords = 0;
  for (var i = 0; i < 800; i++) {
    final s = pack.songs[rnd.nextInt(pack.songs.length)];
    try {
      final m = MidiFile.parse(await pack.bytes(s.number), fallbackTitle: s.title);
      if (m.lines.isEmpty) noWords++;
    } catch (e) {
      bad++;
      stdout.writeln('unreadable ${s.number} ${s.title}: $e');
    }
  }
  stdout.writeln('800 random songs read back: $bad unreadable, $noWords without words');
  for (final n in [1, 145, 91718, 100000, 111871]) {
    final s = pack.songs.where((x) => x.number == n).firstOrNull;
    stdout.writeln('$n: ${s == null ? '(none)' : '${s.title} - ${s.artist}'}');
  }
}
