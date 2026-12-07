// Packs the built web app (build/web) into assets/web_player/web_player.zip, which goes inside the APK so the
// phone can serve it to a computer. Build the web app first:
//
//   flutter build web -t lib/main_web.dart --release --no-web-resources-cdn
//   dart run tool/pack_web_player.dart
//
// Left out: the app's own pictures and sounds (the phone hands those over from itself), and what only other
// kinds of web build use.
import 'dart:io';

import 'package:archive/archive.dart';

void main() {
  final root = Directory('build/web');
  if (!File('${root.path}/main.dart.js').existsSync()) {
    stderr.writeln('Build the web app first (see the top of this file).');
    exit(1);
  }
  final archive = Archive();
  var bytes = 0;
  for (final file in root.listSync(recursive: true).whereType<File>()) {
    final path = file.path.substring(root.path.length + 1).replaceAll('\\', '/');
    if (path.startsWith('assets/assets/') || path.startsWith('canvaskit/skwasm') || path.startsWith('canvaskit/experimental') || path.endsWith('.symbols') || path.endsWith('.map') || path == '.last_build_id') {
      continue;
    }
    final content = file.readAsBytesSync();
    bytes += content.length;
    archive.addFile(ArchiveFile(path, content.length, content));
  }
  final out = File('assets/web_player/web_player.zip')..parent.createSync(recursive: true);
  out.writeAsBytesSync(ZipEncoder().encode(archive));
  stdout.writeln('${archive.length} files, ${(bytes / 1048576).toStringAsFixed(1)} MB, packed to ${(out.lengthSync() / 1048576).toStringAsFixed(1)} MB.');
}
