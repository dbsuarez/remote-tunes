import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import '../features/cloud/cloud_pickers.dart';
import 'web_local_access.dart';

/// Opens the browser's file chooser for songs. A song is read only when it is uploaded (one at a
/// time), so picking hundreds does not fill the page's memory. Gives an empty list if nothing was chosen.
Future<List<PickedFile>> pickSongsFromComputer() {
  final done = Completer<List<PickedFile>>();
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..multiple = true
    ..accept = 'audio/*,.mp3,.m4a,.aac,.flac,.ogg,.opus,.wav';

  void finish() {
    if (done.isCompleted) return;
    final out = <PickedFile>[];
    final files = input.files;
    if (files != null) {
      for (var i = 0; i < files.length; i++) {
        final f = files.item(i);
        if (f == null) continue;
        out.add(PickedFile(name: f.name, size: f.size, open: () => Stream.fromFuture(_read(f))));
      }
    }
    done.complete(out);
  }

  input.addEventListener('change', ((web.Event _) => finish()).toJS);
  // Closing the chooser without picking (supported by current browsers).
  input.addEventListener('cancel', ((web.Event _) => finish()).toJS);
  input.click();
  return done.future;
}

Future<Uint8List> _read(web.File f) async {
  final buffer = await f.arrayBuffer().toDart;
  return buffer.toDart.asUint8List();
}

const _audioExts = {'mp3', 'm4a', 'aac', 'flac', 'ogg', 'opus', 'wav', 'oga', 'weba'};

/// Opens the chooser for songs (or a whole folder) to play right here, with no cloud: each file gets a `blob:` address the
/// player can open. Nothing is uploaded or copied. Gives an empty list if nothing was chosen.
Future<List<LocalSongFile>> pickLocalSongs({required bool folder}) {
  final done = Completer<List<LocalSongFile>>();
  final input = web.HTMLInputElement()..type = 'file';
  if (folder) {
    input.webkitdirectory = true;
  } else {
    input
      ..multiple = true
      ..accept = 'audio/*,.mp3,.m4a,.aac,.flac,.ogg,.opus,.wav';
  }

  void finish() {
    if (done.isCompleted) return;
    final out = <LocalSongFile>[];
    final files = input.files;
    if (files != null) {
      for (var i = 0; i < files.length; i++) {
        final f = files.item(i);
        if (f == null) continue;
        final dot = f.name.lastIndexOf('.');
        final ext = dot > 0 ? f.name.substring(dot + 1).toLowerCase() : '';
        // A folder holds pictures, notes and so on: only songs go in.
        if (!_audioExts.contains(ext)) continue;
        final rel = folder ? f.webkitRelativePath : '';
        final slash = rel.lastIndexOf('/');
        out.add(fileToLocalSong(f, folder: slash > 0 ? rel.substring(0, slash) : ''));
      }
    }
    done.complete(out);
  }

  input.addEventListener('change', ((web.Event _) => finish()).toJS);
  input.addEventListener('cancel', ((web.Event _) => finish()).toJS);
  input.click();
  return done.future;
}

/// Opens the browser's file chooser for one picture. Gives null if nothing was chosen.
Future<Uint8List?> pickCoverFromComputer() {
  final done = Completer<Uint8List?>();
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = 'image/jpeg,image/png,.jpg,.jpeg,.png';

  void finish() {
    if (done.isCompleted) return;
    final f = input.files?.item(0);
    done.complete(f == null ? null : _read(f));
  }

  input.addEventListener('change', ((web.Event _) => finish()).toJS);
  input.addEventListener('cancel', ((web.Event _) => finish()).toJS);
  input.click();
  return done.future;
}

/// Opens the chooser for the notes file with the Cloudflare details and gives its text; null if nothing was chosen or the file
/// is not a small one. It is read in the browser and goes nowhere else.
Future<String?> pickNotesFromComputer() {
  final done = Completer<String?>();
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = '.txt,.md,text/plain';
  void finish() {
    if (done.isCompleted) return;
    final f = input.files?.item(0);
    if (f == null || f.size > 64 * 1024) {
      done.complete(null);
      return;
    }
    done.complete(_read(f).then((bytes) => utf8.decode(bytes, allowMalformed: true)));
  }

  input.addEventListener('change', ((web.Event _) => finish()).toJS);
  input.addEventListener('cancel', ((web.Event _) => finish()).toJS);
  input.click();
  return done.future;
}
