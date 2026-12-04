/// Takes one file out of a `.tar.gz` while it is read, without holding the archive or the file in memory: the gzip is
/// unpacked as a stream and the tar's blocks are followed. Used for a soundfont that is only offered inside an archive.
library;

import 'dart:io';
import 'dart:typed_data';

class TarException implements Exception {
  const TarException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Writes the entry of [archive] whose path ends with [name] to [to], and tells how far the archive has been read
/// (0 to 1, by the unpacked bytes it has, which are only known at the end, so by the entry's own size). Throws a
/// [TarException] if there is no such entry.
Future<void> extractTarGzEntry(File archive, String name, File to, {void Function(double done)? progress}) async {
  final sink = to.openWrite();
  var found = false;
  try {
    // Reading state: a header of 512 bytes, then the entry's data (padded to 512 bytes).
    final header = BytesBuilder(copy: false);
    var inHeader = true;
    var remaining = 0; // data bytes of the entry still to come
    var padding = 0; // padding bytes still to skip
    var writing = false;
    var size = 0;
    var written = 0;
    var finished = false;
    var entryDone = false;

    void startEntry(List<int> h) {
      // An empty block ends the archive.
      if (h.every((b) => b == 0)) {
        finished = true;
        return;
      }
      var end = 0;
      while (end < 100 && h[end] != 0) {
        end++;
      }
      final entry = String.fromCharCodes(h.sublist(0, end));
      // The size is octal text at byte 124 (12 bytes).
      final text = String.fromCharCodes(h.sublist(124, 136)).replaceAll('\u0000', '').trim();
      size = int.tryParse(text, radix: 8) ?? 0;
      final type = h[156];
      final isFile = type == 0 || type == 0x30;
      remaining = size;
      padding = (512 - size % 512) % 512;
      writing = isFile && entry.endsWith(name);
      if (writing) {
        found = true;
        written = 0;
      }
      inHeader = false;
      if (remaining == 0 && padding == 0) inHeader = true;
    }

    await for (final chunk in gzip.decoder.bind(archive.openRead())) {
      var i = 0;
      while (i < chunk.length && !finished && !entryDone) {
        if (inHeader) {
          final need = 512 - header.length;
          final take = need < chunk.length - i ? need : chunk.length - i;
          header.add(chunk.sublist(i, i + take));
          i += take;
          if (header.length == 512) {
            final h = header.takeBytes();
            startEntry(h);
          }
        } else if (remaining > 0) {
          final take = remaining < chunk.length - i ? remaining : chunk.length - i;
          if (writing) {
            sink.add(chunk.sublist(i, i + take));
            written += take;
            if (progress != null && size > 0) progress(written / size);
          }
          i += take;
          remaining -= take;
          if (writing && remaining == 0) entryDone = true;
          if (remaining == 0 && padding == 0) inHeader = true;
        } else {
          final skip = padding < chunk.length - i ? padding : chunk.length - i;
          i += skip;
          padding -= skip;
          if (padding == 0) inHeader = true;
        }
      }
      // Once the entry is out, the rest of the archive is not needed.
      if (entryDone) break;
      if (finished) break;
    }
  } finally {
    await sink.close();
  }
  if (!found) throw TarException('There is no $name in the archive.');
}
