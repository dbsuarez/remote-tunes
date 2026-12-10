// Packs a folder of numbered karaoke files ("000145 - Title - Artist.mid") into songs.rtidx + songs.rtpack.
//
//   dart run tool/build_song_pack.dart <folder with the .mid files> <folder for the pack> [name]
//
// Without a name the files are songs.rtidx and songs.rtpack (the main pack, RemoteTunes/DATA). With a name (say "party") they are
// party.rtidx and party.rtpack: a small pack of your own, to put in RemoteTunes/MyPacks.
import 'dart:io';

import 'package:remote_tunes/features/karaoke/song_pack.dart';

Future<void> main(List<String> args) async {
  if (args.length < 2 || args.length > 3) {
    stderr.writeln('Use: dart run tool/build_song_pack.dart <songs folder> <output folder> [name]');
    exit(64);
  }
  final skipped = <String>[];
  var last = 0;
  final n = await buildSongPack(Directory(args[0]), Directory(args[1]), skipped: skipped, name: args.length == 3 ? args[2] : 'songs', onProgress: (done, total) {
    if (done - last >= 500 || done == total) {
      last = done;
      stdout.writeln('$done / $total');
    }
  });
  stdout.writeln('Packed $n songs into ${args[1]}');
  if (skipped.isNotEmpty) stdout.writeln('Left out ${skipped.length}: ${skipped.take(10).join('; ')}');
}
