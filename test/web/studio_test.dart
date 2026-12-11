import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/core/models/enums.dart';
import 'package:remote_tunes/core/protocol/library_models.dart';
import 'package:remote_tunes/core/protocol/protocol.dart';
import 'package:remote_tunes/core/session/playback_session.dart';
import 'package:remote_tunes/features/music/music_source.dart';
import 'package:remote_tunes/web/studio/panel_layout.dart';
import 'package:remote_tunes/web/studio/studio_shell.dart';
import 'package:shared_preferences/shared_preferences.dart';

RemoteSong song(int id, String title, String artist, String album, [int secs = 200]) =>
    RemoteSong(id: id, title: title, artist: artist, album: album, durationSeconds: secs);

class _Source implements MusicSource {
  final all = [
    song(1, 'Alpha', 'The Band', 'First Album'),
    song(2, 'Bravo', 'The Band', 'First Album'),
    song(3, 'Charlie', 'Solo Act', 'Other Album'),
  ];
  final played = <(List<int>, int?)>[];
  final queueItemsPlayed = <int>[];
  final queued = <(List<int>, bool)>[];
  final addedToPlaylist = <(int, List<int>)>[];
  final asked = <String>[];

  @override
  Future<LibraryPage<RemoteSong>> songs({
    String query = '',
    String? artist,
    String? album,
    String? view,
    int? playlistId,
    int? folderId,
    String? groupKind,
    String? groupValue,
    String? sort,
    int offset = 0,
    int limit = 50,
  }) async {
    asked.add('q=$query artist=$artist album=$album playlist=$playlistId');
    var list = all.where((s) => query.isEmpty || s.title.toLowerCase().contains(query.toLowerCase())).toList();
    if (artist != null) list = list.where((s) => s.artist == artist).toList();
    if (album != null) list = list.where((s) => s.album == album).toList();
    if (playlistId == 7) list = [all[2], all[0]];
    return LibraryPage(items: list, total: list.length, offset: 0, totalSeconds: list.length * 200);
  }

  @override
  Future<LibraryPage<RemotePlaylist>> playlists({String query = '', int offset = 0, int limit = 50}) async =>
      const LibraryPage(items: [RemotePlaylist(id: 7, name: 'My Mix', songCount: 2)], total: 1, offset: 0);

  @override
  Future<LibraryPage<RemoteArtist>> artists({String query = '', int offset = 0, int limit = 50}) async => const LibraryPage(
      items: [RemoteArtist(name: 'The Band', songCount: 2, albumCount: 1), RemoteArtist(name: 'Solo Act', songCount: 1, albumCount: 1)], total: 2, offset: 0);

  @override
  Future<LibraryPage<RemoteAlbum>> albums({String query = '', String? artist, int offset = 0, int limit = 50}) async => const LibraryPage(
      items: [RemoteAlbum(name: 'First Album', artist: 'The Band', songCount: 2)], total: 1, offset: 0);

  @override
  Future<void> playSongs(List<int> songIds, {int? startSongId, bool keepQueue = false}) async => played.add((songIds, startSongId));

  @override
  Future<QueueSnapshot> loadQueue() async => QueueSnapshot(
        items: [
          RemoteQueueItem(queueItemId: 1, song: all[0], isCurrent: true),
          RemoteQueueItem(queueItemId: 2, song: all[1], isCurrent: false),
          RemoteQueueItem(queueItemId: 3, song: all[2], isCurrent: false),
        ],
        currentIndex: 0,
      );

  @override
  Future<void> playQueueItem(int id) async => queueItemsPlayed.add(id);

  @override
  Future<void> queueSongs(List<int> songIds, {bool playNext = false}) async => queued.add((songIds, playNext));

  @override
  Future<int> addToPlaylist(int playlistId, List<int> songIds) async {
    addedToPlaylist.add((playlistId, songIds));
    return songIds.length;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Session implements PlaybackSession {
  _Session(this.state);

  @override
  PlaybackState state;
  final calls = <String>[];
  @override
  final _Source source = _Source();

  @override
  bool get enabled => true;
  @override
  bool get isRemote => true;
  @override
  Future<void> toggle() async => calls.add('toggle');
  @override
  Future<void> next() async => calls.add('next');
  @override
  Future<void> previous() async => calls.add('previous');
  @override
  Future<void> seek(int seconds) async => calls.add('seek $seconds');
  @override
  Future<void> setVolume(double volume) async => calls.add('volume');
  @override
  Future<void> setSpeed(double speed) async {}
  @override
  Future<void> setShuffle(bool enabled) async => calls.add('shuffle $enabled');
  @override
  Future<void> setRepeat(RepeatMode mode) async => calls.add('repeat ${mode.name}');
  @override
  Future<void> setSleepTimer(int minutes, {bool finishSong = false}) async {}
  @override
  Future<void> setFavorite(int songId, bool favorite) async => calls.add('favorite $favorite');
  @override
  Future<RemoteLyrics> lyrics(int songId) async => const RemoteLyrics(found: true, synced: '[00:00.00] First line\n[00:10.00] Second line\n[00:20.00] Third line');
  @override
  Widget art(int? songId, {required double size, double? radius}) => SizedBox(key: ValueKey('cover-$songId-${size.round()}'), width: size, height: size);
}

void main() {
  late _Session session;
  late StudioSizes sizes;

  setUp(() {
    // A plain background (the moving colours never stop moving, which a test waits for).
    SharedPreferences.setMockInitialValues({'lyric_stage_backdrop': '{"k":"plain","d":0.45}'});
    session = _Session(const PlaybackState(title: 'Alpha', artist: 'The Band', album: 'First Album', songId: 1, isPlaying: true, positionSeconds: 5, durationSeconds: 200));
    sizes = StudioSizes();
  });

  /// The bar slides in. Not pumpAndSettle: the words may move on for longer than the bar stays (on a slow computer).
  Future<void> barIn(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> open(WidgetTester tester, {Size size = const Size(1400, 800)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: ThemeData.dark(), home: StudioShell(session: session, sizes: sizes)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> done(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('three panels and the bar: the library on the left, the songs in the middle, the song on the right', (tester) async {
    await open(tester);
    expect(find.byKey(const Key('panel-left')), findsOneWidget);
    expect(find.byKey(const Key('panel-middle')), findsOneWidget);
    expect(find.byKey(const Key('panel-right')), findsOneWidget);
    expect(tester.getCenter(find.byKey(const Key('panel-left'))).dx, lessThan(tester.getCenter(find.byKey(const Key('panel-middle'))).dx));
    expect(tester.getCenter(find.byKey(const Key('panel-middle'))).dx, lessThan(tester.getCenter(find.byKey(const Key('panel-right'))).dx));
    expect(find.text('Your library'), findsOneWidget);
    expect(find.byKey(const ValueKey('lib-playlist-7')), findsOneWidget);
    expect(find.byKey(const Key('studio-title')), findsOneWidget);
    expect(find.text('All songs'), findsWidgets);
    expect(find.byKey(const ValueKey('song-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('song-3')), findsOneWidget);
    expect(find.byKey(const Key('np-title')), findsOneWidget);
    expect(find.byKey(const Key('bar-title')), findsOneWidget);
    expect(find.byKey(const Key('song-playing-mark')), findsOneWidget, reason: 'Alpha plays');
    await done(tester);
  });

  testWidgets('the tabs show playlists, artists and albums; choosing one fills the middle', (tester) async {
    await open(tester);
    // The playlist wears the cover of its first song, not the plain icon.
    expect(session.source.asked, contains('q= artist=null album=null playlist=7'));
    expect(find.descendant(of: find.byKey(const ValueKey('lib-playlist-7')), matching: find.byIcon(Icons.queue_music_rounded)), findsNothing);
    await tester.tap(find.byKey(const ValueKey('lib-playlist-7')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('studio-title'))).data, 'My Mix');
    expect(find.byKey(const ValueKey('song-2')), findsNothing);
    expect(find.byKey(const ValueKey('song-3')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('lib-tab-artists')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('lib-artist-The Band')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('studio-title'))).data, 'The Band');
    expect(find.byKey(const ValueKey('song-3')), findsNothing);
    expect(find.byKey(const ValueKey('song-2')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('lib-tab-albums')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('lib-album-First Album-The Band')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('studio-title'))).data, 'First Album');
    expect(session.source.asked.last, contains('album=First Album'));
    // The box over the list narrows it.
    await tester.enterText(find.byKey(const Key('lib-filter')), 'zzz');
    await tester.pump();
    expect(find.byKey(const ValueKey('lib-album-First Album-The Band')), findsNothing);
    await done(tester);
  });

  testWidgets('a tap on a song plays it from there; the big button plays all; shuffle sets shuffle first', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('song-2')));
    await tester.pump();
    expect(session.source.played.last.$1, [1, 2, 3]);
    expect(session.source.played.last.$2, 2);
    await tester.tap(find.byKey(const Key('studio-shuffle-all')));
    await tester.pump();
    expect(session.calls, contains('shuffle true'));
    expect(session.source.played.length, 2);
    await done(tester);
  });

  testWidgets('the search at the top shows the songs that match', (tester) async {
    await open(tester);
    await tester.enterText(find.byKey(const Key('studio-search')), 'char');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(find.byKey(const ValueKey('song-3')), findsOneWidget);
    expect(find.byKey(const ValueKey('song-1')), findsNothing);
    expect(tester.widget<Text>(find.byKey(const Key('studio-title'))).data, 'Results for "char"');
    await tester.tap(find.byKey(const Key('studio-home')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('song-1')), findsOneWidget);
    await done(tester);
  });

  testWidgets('the controls along the bottom', (tester) async {
    await open(tester);
    expect(find.text('0:05'), findsOneWidget);
    await tester.tap(find.byKey(const Key('bar-play')));
    await tester.tap(find.byKey(const Key('bar-next')));
    await tester.tap(find.byKey(const Key('bar-previous')));
    await tester.tap(find.byKey(const Key('bar-shuffle')));
    await tester.tap(find.byKey(const Key('bar-repeat')));
    await tester.pump();
    expect(session.calls, ['toggle', 'next', 'previous', 'shuffle true', 'repeat queue']);
    await done(tester);
  });

  testWidgets('the right panel shows the song, and the lyrics around the line being sung', (tester) async {
    await open(tester);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.widget<Text>(find.byKey(const Key('np-title'))).data, 'Alpha');
    expect(find.text('First line'), findsOneWidget);
    expect(find.text('Second line'), findsOneWidget);
    await done(tester);
  });

  testWidgets('the Lyrics tab shows all the words, lights the line being sung, and a tap on a line seeks to it', (tester) async {
    await open(tester);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byKey(const Key('np-lyrics')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('lyrics-list')), findsOneWidget);
    for (final i in [0, 1, 2]) {
      expect(find.byKey(ValueKey('lyric-$i')), findsOneWidget);
    }
    expect(tester.widget<Text>(find.byKey(const ValueKey('lyric-0'))).style!.color, Colors.white, reason: 'the line being sung');
    expect(tester.widget<Text>(find.byKey(const ValueKey('lyric-2'))).style!.color!.a, lessThan(1));
    await tester.tap(find.byKey(const ValueKey('lyric-1')));
    await tester.pump();
    expect(session.calls, contains('seek 10'));
    await tester.tap(find.byKey(const ValueKey('right-tab-now')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('np-title')), findsOneWidget);
    await done(tester);
  });

  testWidgets('the full-screen lyrics: only the words over a background, from the bar or the Lyrics tab, with play, the queue and a way out', (tester) async {
    await open(tester);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byKey(const Key('bar-lyrics-full')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stage-current')), findsOneWidget);
    expect(find.byKey(const Key('studio-search')), findsNothing, reason: 'nothing but the words');
    expect(find.text('First line', findRichText: true), findsWidgets);
    // A tap shows the bar: play, previous, next, the queue, the background, and the way out.
    await tester.tap(find.byKey(const Key('stage-tap')));
    await barIn(tester);
    await tester.tap(find.byKey(const Key('web-stage-play')));
    await tester.tap(find.byKey(const Key('web-stage-next')));
    expect(session.calls, containsAll(['toggle', 'next']));
    await tester.tap(find.byKey(const Key('stage-songs')));
    await tester.pumpAndSettle();
    // Each song of that queue has its cover.
    expect(find.descendant(of: find.byKey(const ValueKey('stage-queue-2')), matching: find.byWidgetPredicate((w) => w.key.toString().contains('cover-'))), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('stage-queue-2')));
    await tester.pumpAndSettle();
    expect(session.source.queueItemsPlayed, [2]);
    await tester.tap(find.byKey(const Key('stage-tap')));
    await barIn(tester);
    await tester.tap(find.byKey(const Key('stage-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('studio-search')), findsOneWidget, reason: 'back on the studio');
    // From the Lyrics tab too.
    await tester.tap(find.byKey(const ValueKey('right-tab-lyrics')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('lyrics-full')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stage-current')), findsOneWidget);
    await done(tester);
  });

  testWidgets('the song panel: where it plays from, the heart, the menu of the song, About the artist and Next in the queue', (tester) async {
    await open(tester);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('np-context'))).data, 'All songs');
    await tester.tap(find.byKey(const Key('np-favorite')));
    expect(session.calls, contains('favorite true'));
    // The menu of the song.
    await tester.tap(find.byKey(const Key('np-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to the queue'));
    await tester.pumpAndSettle();
    expect(session.source.queued.last.$1, [1]);
    expect(session.source.queued.last.$2, isFalse);
    await tester.tap(find.byKey(const Key('np-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to a playlist'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('np-add-to-7')));
    await tester.pumpAndSettle();
    expect(session.source.addedToPlaylist.last.$2, [1]);
    // About the artist, with how many songs there are in the library, goes to the artist (the panel is scrolled to it).
    await tester.drag(find.byKey(const Key('np-title')), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('2 songs in your library'), findsOneWidget);
    await tester.tap(find.byKey(const Key('np-artist-card')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('studio-title'))).data, 'The Band');
    await tester.drag(find.byKey(const Key('np-artist-card')), const Offset(0, 600));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('np-context'))).data, 'The Band');
    // And the album, from the menu.
    await tester.tap(find.byKey(const Key('np-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Go to the album'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('studio-title'))).data, 'First Album');
    // Next in the queue opens the queue.
    await tester.drag(find.byKey(const Key('np-title')), const Offset(0, -500));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('np-next-card')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('queue-list')), findsOneWidget);
    await done(tester);
  });

  testWidgets('the full-screen lyrics move with the song when the player is the same object that changes (the cloud player)', (tester) async {
    tester.view.physicalSize = const Size(1400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late StateSetter rebuild;
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: StatefulBuilder(builder: (context, setState) {
        rebuild = setState;
        return StudioShell(session: session, sizes: sizes);
      }),
    ));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.tap(find.byKey(const Key('bar-lyrics-full')));
    await tester.pumpAndSettle();
    String current() => tester.widget<Text>(find.descendant(of: find.byKey(const Key('stage-current')), matching: find.byType(Text)).last).textSpan!.toPlainText();
    expect(current(), 'First line');
    // The same player object, a later position.
    session.state = const PlaybackState(title: 'Alpha', artist: 'The Band', songId: 1, isPlaying: true, positionSeconds: 12, durationSeconds: 200);
    rebuild(() {});
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(current(), 'Second line');
    await done(tester);
  });

  testWidgets('the Queue tab lists what is queued, marks the one playing, and a tap plays that one', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('right-tab-queue')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('queue-list')), findsOneWidget);
    expect(find.byKey(const ValueKey('queue-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('queue-3')), findsOneWidget);
    expect(find.text('Next up · The Band'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('queue-3')));
    await tester.pump();
    expect(session.source.queueItemsPlayed, [3]);
    await done(tester);
  });

  testWidgets('keys: space plays and pauses, the arrows seek and change the volume, and typing in a box is left alone', (tester) async {
    await open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(session.calls, ['toggle', 'seek 10', 'seek 0', 'volume']);
    session.calls.clear();
    await tester.tap(find.byKey(const Key('studio-search')));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump(const Duration(milliseconds: 500));
    expect(session.calls, isEmpty, reason: 'a space typed in the search box does not pause the music');
    await done(tester);
  });

  testWidgets('the headings sort the songs, and the order is the one that plays', (tester) async {
    await open(tester);
    List<int> shown() => [1, 2, 3]..sort((a, b) => tester.getTopLeft(find.byKey(ValueKey('song-$a'))).dy.compareTo(tester.getTopLeft(find.byKey(ValueKey('song-$b'))).dy));
    expect(shown(), [1, 2, 3]);
    await tester.tap(find.byKey(const ValueKey('sort-title')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('sort-title')));
    await tester.pump();
    expect(shown(), [3, 2, 1], reason: 'Z to A: Charlie, Bravo, Alpha');
    await tester.tap(find.byKey(const ValueKey('song-3')));
    await tester.pump();
    expect(session.source.played.last.$1, [3, 2, 1]);
    expect(session.source.played.last.$2, 3);
    await tester.tap(find.byKey(const ValueKey('sort-title')));
    await tester.pump();
    expect(shown(), [1, 2, 3], reason: 'a third tap goes back to the order given');
    await done(tester);
  });

  testWidgets('the list is compact, one line a song; the view button changes it, and the choice is remembered', (tester) async {
    await open(tester);
    Finder inRow(Finder what) => find.descendant(of: find.byKey(const ValueKey('song-2')), matching: what);
    final cover = inRow(find.byKey(const ValueKey('cover-2-40')));
    expect(cover, findsNothing);
    final title = tester.getCenter(inRow(find.text('Bravo')));
    final artist = tester.getCenter(inRow(find.text('The Band')));
    expect(artist.dy, closeTo(title.dy, 2), reason: 'on the same line');
    expect(artist.dx, greaterThan(title.dx));
    final compact = tester.getSize(find.byKey(const ValueKey('song-2'))).height;
    expect(compact, lessThan(40));

    await tester.tap(find.byKey(const Key('studio-view')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('view-list')));
    await tester.pumpAndSettle();
    expect(cover, findsOneWidget);
    expect(tester.getSize(find.byKey(const ValueKey('song-2'))).height, greaterThan(compact));

    await done(tester);
    await open(tester);
    expect(cover, findsOneWidget, reason: 'remembered');
    await done(tester);
  });

  testWidgets('in the compact list the songs sort by artist too', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('sort-artist')));
    await tester.pump();
    double top(int id) => tester.getTopLeft(find.byKey(ValueKey('song-$id'))).dy;
    expect(top(3), lessThan(top(1)), reason: 'Solo Act before The Band');
    await done(tester);
  });

  testWidgets('the menu of a row: play next, add to the queue, add to a playlist', (tester) async {
    await open(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.byKey(const ValueKey('song-2'))));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('song-menu-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Play next'));
    await tester.pumpAndSettle();
    expect(session.source.queued.last.$1, [2]);
    expect(session.source.queued.last.$2, isTrue);
    await mouse.moveTo(tester.getCenter(find.byKey(const ValueKey('song-3'))));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('song-menu-3')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to the queue'));
    await tester.pumpAndSettle();
    expect(session.source.queued.last.$1, [3]);
    expect(session.source.queued.last.$2, isFalse);
    await mouse.moveTo(tester.getCenter(find.byKey(const ValueKey('song-1'))));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('song-menu-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to a playlist'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('add-to-7')));
    await tester.pumpAndSettle();
    expect(session.source.addedToPlaylist.last.$1, 7);
    expect(session.source.addedToPlaylist.last.$2, [1]);
    await mouse.removePointer();
    await done(tester);
  });

  testWidgets('a narrow window shows pages instead of panels, with the compact bar', (tester) async {
    await open(tester, size: const Size(420, 800));
    expect(find.byKey(const Key('studio-pages')), findsOneWidget);
    expect(find.byKey(const Key('bar-compact')), findsOneWidget);
    expect(find.byKey(const Key('panel-left')), findsNothing);
    expect(find.byKey(const ValueKey('song-1')), findsOneWidget, reason: 'it opens on the songs');
    await tester.tap(find.descendant(of: find.byKey(const Key('studio-pages')), matching: find.text('Library')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('lib-playlist-7')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('studio-title'))).data, 'My Mix', reason: 'choosing something shows the songs');
    await tester.tap(find.descendant(of: find.byKey(const Key('studio-pages')), matching: find.text('Playing')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('np-title')), findsOneWidget);
    await tester.tap(find.byKey(const Key('bar-play')));
    expect(session.calls, contains('toggle'));
    expect(tester.takeException(), isNull);
    await done(tester);
  });

  testWidgets('the panels are dragged wider and narrower, within limits, and remembered', (tester) async {
    await open(tester);
    final left0 = tester.getSize(find.byKey(const Key('panel-left'))).width;
    expect(left0, StudioSizes.defaultLeft);
    await tester.drag(find.byKey(const Key('handle-left')), const Offset(80, 0));
    await tester.pump();
    expect(tester.getSize(find.byKey(const Key('panel-left'))).width, closeTo(left0 + 80, 2));
    await tester.drag(find.byKey(const Key('handle-left')), const Offset(900, 0));
    await tester.pump();
    expect(tester.getSize(find.byKey(const Key('panel-left'))).width, StudioSizes.leftRange.max);
    final right0 = tester.getSize(find.byKey(const Key('panel-right'))).width;
    await tester.drag(find.byKey(const Key('handle-right')), const Offset(-60, 0));
    await tester.pump();
    expect(tester.getSize(find.byKey(const Key('panel-right'))).width, greaterThan(right0 + 30));
    // Kept: a new page reads them again.
    final again = await StudioSizes.load();
    expect(again.left, StudioSizes.leftRange.max);
    expect(again.right, greaterThan(right0 + 30));
    await done(tester);
  });

  testWidgets('the right panel can be hidden and shown again, and the middle keeps its room on a narrow window', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('studio-hide-right')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('panel-right')), findsNothing);
    await tester.tap(find.byKey(const Key('studio-right-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('panel-right')), findsOneWidget);
    await done(tester);
    await open(tester, size: const Size(1000, 700));
    expect(tester.getSize(find.byKey(const Key('panel-middle'))).width, greaterThanOrEqualTo(StudioSizes.middleMin - 1));
    expect(tester.takeException(), isNull);
    await done(tester);
  });

  testWidgets('the buttons at the end of the top bar sit against the right edge', (tester) async {
    for (final width in [1000.0, 1400.0, 1900.0]) {
      await open(tester, size: Size(width, 800));
      expect(tester.getRect(find.byKey(const Key('studio-right-toggle'))).right, width - 16, reason: '$width wide');
      expect(tester.takeException(), isNull);
      await done(tester);
    }
  });
}
