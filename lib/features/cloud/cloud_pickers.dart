import 'dart:typed_data';

import 'package:flutter/widgets.dart' show BuildContext;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A file chosen to upload: its name, its size, and a way to read it (called when it is uploaded, so
/// a long list is never all held in memory).
class PickedFile {
  const PickedFile({required this.name, required this.size, required this.open});

  final String name;
  final int size;
  final Stream<List<int>> Function() open;

  /// The file name without its extension.
  String get baseName {
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }

  /// The extension without the dot, lowercase (empty if none).
  String get ext {
    final dot = name.lastIndexOf('.');
    return dot > 0 && dot < name.length - 1 ? name.substring(dot + 1).toLowerCase() : '';
  }
}

/// Lets the user pick a notes file with the Cloudflare details and gives its text (null: not offered
/// here, or nothing picked). The phone app and tests provide one.
final cloudNotesPickerProvider = Provider<Future<String?> Function(BuildContext context)?>((ref) => null);

/// Lets the user pick songs to upload (the web page provides one; the phone uploads from the Library).
/// An empty list means nothing was picked.
final cloudSongPickerProvider = Provider<Future<List<PickedFile>> Function()?>((ref) => null);

/// A song file picked from this computer, to play in the browser without the cloud: [url] is a `blob:` address of the file,
/// [folder] the folder it was in when a whole folder was picked (`Artist/Album`, empty for single files).
class LocalSongFile {
  const LocalSongFile({required this.name, required this.url, this.folder = '', this.size = 0, this.modified = 0, this.read});

  final String name;
  final String url;
  final String folder;
  final int size;

  /// When the file was last changed (milliseconds), with its size and place: what tells the same song again.
  final int modified;

  /// Reads a slice of the file (the tags are read from the start or the end, not the whole file). Null: no tags.
  final Future<Uint8List> Function(int start, int end)? read;

  /// A name for this file that stays the same between visits (for edits kept in the browser).
  String get key => '$folder/$name|$size';
}

/// Lets the user pick songs (or a whole folder) from the computer to play in the browser, offline (null: not offered here).
final localSongPickerProvider = Provider<Future<List<LocalSongFile>> Function({required bool folder})?>((ref) => null);

/// Lets the user pick a picture to use as a cover (null: not offered here). Gives null if nothing was picked.
final cloudCoverPickerProvider = Provider<Future<Uint8List?> Function(BuildContext context)?>((ref) => null);
