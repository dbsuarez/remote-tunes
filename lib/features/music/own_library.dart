/// What a music source can also do when it is this phone's own library: change a song's details, mark it, remove it. The song
/// menus (the lists, search, folders, the queue, Now Playing) offer these when the source is one, so each can do the same.
/// Only the interface is here: it is also built for the web page, which has none of the phone's code.
library;

import 'package:flutter/widgets.dart';

import '../../core/song_list_style.dart';
import 'music_browser.dart';

abstract interface class OwnLibrary {
  /// *Edit info*: asks and saves. True if something was saved.
  Future<bool> editSong(BuildContext context, int songId);

  Future<void> markAudiobook(BuildContext context, int songId, bool audiobook);

  Future<void> removeSong(BuildContext context, int songId);

  /// The library opened at [target], with everything its own list offers.
  Widget libraryPage(LibraryTarget target, SongListSize size);
}
