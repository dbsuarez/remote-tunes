/// Handing a file of this phone to another device over the local network (a TV, a computer's browser).
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:shelf/shelf.dart';

/// The song file, or the part of it that was asked for: a player asks for ranges to move about in it.
Future<Response> audioFileResponse(Request request, File file, {String? type}) async {
  try {
    final size = await file.length();
    var start = 0;
    var end = size - 1;
    var status = 200;
    final range = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(request.headers['range'] ?? '');
    if (range != null && size > 0) {
      final from = range.group(1)!;
      final to = range.group(2)!;
      if (from.isEmpty && to.isNotEmpty) {
        start = math.max(0, size - int.parse(to));
      } else if (from.isNotEmpty) {
        start = int.parse(from);
        if (to.isNotEmpty) end = math.min(end, int.parse(to));
      }
      if (start > end || start >= size) {
        return Response(416, headers: {'content-range': 'bytes */$size'});
      }
      status = 206;
    }
    return Response(
      status,
      body: file.openRead(start, end + 1),
      headers: {
        'content-type': type ?? audioTypeOf(file.path),
        'accept-ranges': 'bytes',
        'content-length': '${end - start + 1}',
        if (status == 206) 'content-range': 'bytes $start-$end/$size',
      },
    );
  } on FileSystemException {
    return Response.notFound('No such song.');
  }
}

String audioTypeOf(String path) {
  final dot = path.lastIndexOf('.');
  return switch (dot < 0 ? '' : path.substring(dot + 1).toLowerCase()) {
    'mp3' => 'audio/mpeg',
    'm4a' || 'aac' => 'audio/mp4',
    'ogg' || 'opus' => 'audio/ogg',
    'flac' => 'audio/flac',
    'wav' => 'audio/wav',
    _ => 'application/octet-stream',
  };
}

String imageTypeOf(Uint8List b) => b.length > 4 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47 ? 'image/png' : 'image/jpeg';

String videoTypeOf(String path) {
  final dot = path.lastIndexOf('.');
  return switch (dot < 0 ? '' : path.substring(dot + 1).toLowerCase()) {
    'mp4' || 'm4v' => 'video/mp4',
    'webm' => 'video/webm',
    'mkv' => 'video/x-matroska',
    'mov' => 'video/quicktime',
    '3gp' => 'video/3gpp',
    'mpg' || 'mpeg' || 'vob' => 'video/mpeg',
    _ => 'application/octet-stream',
  };
}
