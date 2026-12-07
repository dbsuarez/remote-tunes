import '../../core/song_sort.dart';
import '../../core/models/enums.dart';
import '../../core/protocol/library_models.dart';
import 'playback_engine.dart';
import 'queue/playable_song.dart';

/// A [PlaybackEngine] with a managed queue (Phase 2). The Phase 1 simulated
/// engine is not queue-aware, so the server checks for this interface before
/// accepting queue commands.
abstract class QueueAwareEngine implements PlaybackEngine {
  /// Makes this phone's speaker silent while the song plays on (a TV): the song, the queue and the position carry on as they are.
  Future<void> setSilent(bool silent);

  /// The player's own clock for the song shown, in ms. Null when there is none to go by: nothing is loaded, or
  /// Next is still fading into the song.
  int? get clockMs;

  /// How long the crossfade into the song shown takes, while Next or Previous is still fading into it (0: none).
  int get fadingInMs;

  /// Where in this song the fade into the one that follows begins, and how long it takes (null: it will not fade).
  ({int atMs, int overMs})? get endFade;

  /// The song playing (a file of this phone, or an internet address), and the one that will follow it: what a TV is given to play.
  PlayableSong? get currentSong;
  PlayableSong? get upcomingSong;

  /// The details of a library song were changed: the queue and what is playing show them.
  Future<void> songInfoChanged(int libraryId, {required String title, required String artist, required String album});

  /// Replaces the queue and starts playing [songs] at [startIndex].
  /// [startIndex] is the song picked to start. Null (no song picked, as with *Play all*): the first,
  /// or any of them when shuffle is on.
  Future<void> playSongs(List<PlayableSong> songs, {int? startIndex});

  /// Plays [songs] now without clearing the queue: they go in right after the
  /// current song, and the first one starts.
  Future<void> playNow(List<PlayableSong> songs);

  /// Plays an internet audio URL now, replacing the queue. Throws a
  /// [PlaybackException] with a plain-language reason if the link can't work.
  Future<void> playUrl(String url,
      {String? title,
      String? artist,
      String? album,
      String? licenseUrl,
      String? imageUrl});

  /// Adds an internet audio URL to the end of the queue (after the same checks
  /// as [playUrl]). Does not start playback unless nothing is loaded.
  Future<void> enqueueUrl(String url,
      {String? title,
      String? artist,
      String? album,
      String? licenseUrl,
      String? imageUrl});

  /// Appends songs (or inserts them after the current one). Does not start
  /// playback.
  Future<void> enqueue(List<PlayableSong> songs, {bool playNext = false});

  Future<void> removeQueueItem(int queueItemId);
  Future<void> moveQueueItem(int queueItemId, int newIndex);

  /// Rewrites the queue in an order (one of the queue sorts).
  Future<void> sortQueue(SongSort sort);
  Future<void> clearQueue();
  Future<void> playQueueItem(int queueItemId);
  Future<void> setRepeatMode(RepeatMode mode);
  Future<void> setShuffle(bool enabled);

  /// Playback speed, 0.5–2.0 (1.0 = normal).
  Future<void> setSpeed(double speed);

  QueueSnapshot queueSnapshot();
}
