import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:remote_tunes/core/protocol/library_models.dart';
import 'package:remote_tunes/core/protocol/protocol.dart';
import 'package:remote_tunes/core/keep_alive.dart';
import 'package:remote_tunes/features/computer/computer_speaker.dart';
import 'package:remote_tunes/features/player/playback_log.dart';
import 'package:remote_tunes/features/tv/cast_ports.dart';
import 'package:remote_tunes/features/tv/tv_protocol.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';
import 'package:remote_tunes/features/player/queue/playable_song.dart';
import 'package:remote_tunes/features/player/queue_aware_engine.dart';
import 'package:remote_tunes/features/player/server/player_library.dart';
import 'package:remote_tunes/features/tv/cast_file_server.dart';
import 'package:remote_tunes/features/tv/cast_player.dart';
import 'package:remote_tunes/features/tv/tv_cast_controller.dart';
import 'package:remote_tunes/features/tv/tv_catalogue.dart';
import 'package:remote_tunes/features/tv/tv_display_server.dart';
import 'package:remote_tunes/features/tv/tv_link.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../karaoke/karaoke_session_test.dart' show FakeKaraokeEngine;

class _Library implements PlayerLibrary {
  _Library(this.file);
  final File file;

  @override
  Future<File?> audioFileFor(int songId) async => songId == 1 ? file : null;

  @override
  Future<RemoteLyrics> lyrics(int songId) async => songId == 1 ? const RemoteLyrics(found: true, synced: '[00:01.00]Hello there\n[00:05.00]Second line') : const RemoteLyrics();

  @override
  Future<Uint8List?> artThumbnail(int songId, {int size = 96}) async => songId == 1 ? Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3]) : null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Engine implements QueueAwareEngine {
  final calls = <String>[];
  final _states = StreamController<PlaybackState>.broadcast();
  @override
  PlaybackState state = const PlaybackState(songId: 1, title: 'One', artist: 'Band', durationSeconds: 200, positionSeconds: 5, isPlaying: true);

  void emit(PlaybackState s) {
    state = s;
    _states.add(s);
  }

  PlayableSong? song = const PlayableSong(id: 1, title: 'One', artist: 'Band', album: 'A', filePath: '/m/one.mp3');
  PlayableSong? upcoming = const PlayableSong(id: 2, title: 'Two', artist: 'Band', album: 'A', filePath: '/m/two.mp3');

  @override
  PlayableSong? get currentSong => song;
  @override
  PlayableSong? get upcomingSong => upcoming;

  @override
  Stream<PlaybackState> get states => _states.stream;
  /// The player's own clock: it moves on by itself unless [stuckAt] says otherwise.
  bool clockMoves = true;
  int? stuckAt;
  int _ticks = 0;
  @override
  int fadingInMs = 0;
  @override
  ({int atMs, int overMs})? endFade;
  @override
  int? get clockMs => clockMoves ? (++_ticks) * 100 : stuckAt;

  @override
  Future<void> setSilent(bool silent) async => calls.add('silent $silent');
  @override
  Future<void> pause() async => calls.add('pause');
  @override
  Future<void> toggle() async => calls.add('toggle');
  @override
  Future<void> next() async => calls.add('next');
  @override
  Future<void> previous() async => calls.add('previous');
  @override
  Future<void> seek(int s) async => calls.add('seek $s');
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Link implements CastLink {
  final sent = <String>[];
  final songs = <int>[];
  final backs = StreamController<bool>.broadcast();
  final all = <(String, Map<String, Object?>)>[];
  @override
  String get tv => 'a computer';
  @override
  Stream<Map<String, Object?>> get messages => const Stream.empty();
  @override
  Stream<bool> get back => backs.stream;
  @override
  Future<void> get lost => Completer<void>().future;
  @override
  bool get isLost => false;
  @override
  void send(String kind, [Map<String, Object?> data = const {}]) {
    all.add((kind, data));
    if (kind == TvTo.castState) sent.add('${data['positionMs']} ${data['playing']}');
    if (kind == TvTo.cast) songs.add(data['positionMs'] as int);
  }

  @override
  Future<void> release() async {}
}

class _CastPlayer implements CastPlayer {
  @override
  bool completed = false;
  @override
  Future<void> setVolume(double value) async {}
  final calls = <String>[];
  @override
  int positionMs = 0;
  @override
  bool playing = false;
  @override
  Future<void> load(String url, {int startMs = 0, bool play = true}) async {
    calls.add('load $url @$startMs ${play ? 'play' : 'wait'}');
    positionMs = startMs;
    playing = play;
  }

  @override
  Future<void> preload(String url) async => calls.add('preload $url');

  @override
  Future<void> play() async {
    calls.add('play');
    playing = true;
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    playing = false;
  }

  @override
  Future<void> seek(int ms) async {
    calls.add('seek $ms');
    positionMs = ms;
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    playing = false;
  }

  @override
  bool broken = false;

  @override
  Future<void> reload({int startMs = 0, bool play = true}) async {
    calls.add('reload @$startMs ${play ? 'play' : 'wait'}');
    broken = false;
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  late Directory dir;
  late File song;

  setUp(() {
    HttpOverrides.global = null;
    TvLink.keepAlive = const NoKeepAlive();
    SharedPreferences.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('cast');
    song = File('${dir.path}/one.mp3')..writeAsBytesSync(List<int>.generate(1000, (i) => i % 251));
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('the song is given only with the key, whole or by range; the cover too', () async {
    final server = CastFileServer(_Library(song));
    final port = await server.start();
    final base = 'http://127.0.0.1:$port/cast';
    expect((await http.get(Uri.parse('$base/audio/1'))).statusCode, 403);
    expect((await http.get(Uri.parse('$base/audio/1?k=wrong'))).statusCode, 403);
    final whole = await http.get(Uri.parse('$base/audio/1?k=${server.key}'));
    expect(whole.statusCode, 200);
    expect(whole.bodyBytes.length, 1000);
    expect(whole.headers['content-type'], 'audio/mpeg');
    final part = await http.get(Uri.parse('$base/audio/1?k=${server.key}'), headers: {'range': 'bytes=100-199'});
    expect(part.statusCode, 206);
    expect(part.bodyBytes, song.readAsBytesSync().sublist(100, 200));
    expect(part.headers['content-range'], 'bytes 100-199/1000');
    final tail = await http.get(Uri.parse('$base/audio/1?k=${server.key}'), headers: {'range': 'bytes=990-'});
    expect(tail.bodyBytes.length, 10);
    final last = await http.get(Uri.parse('$base/audio/1?k=${server.key}'), headers: {'range': 'bytes=-5'});
    expect(last.bodyBytes.length, 5);
    expect((await http.get(Uri.parse('$base/audio/1?k=${server.key}'), headers: {'range': 'bytes=5000-'})).statusCode, 416);
    expect((await http.get(Uri.parse('$base/audio/2?k=${server.key}'))).statusCode, 404);
    final art = await http.get(Uri.parse('$base/art/1?k=${server.key}'));
    expect(art.headers['content-type'], 'image/png');
    expect((await http.get(Uri.parse('$base/../etc?k=${server.key}'))).statusCode, anyOf(403, 404));
    await server.stop();
  });

  test('a phone whose song clock has stopped (or is not the song yet) does not pull the speaker back', () async {
    PlaybackLog.clear();
    final engine = _Engine();
    final link = _Link();
    final cast = TvCastController(engine: engine, server: const ComputerSongs(), link: link, library: _Library(song), resendEvery: const Duration(milliseconds: 20));
    Future<void> some() => Future<void>.delayed(const Duration(milliseconds: 120));
    await cast.start();
    await some();
    expect(link.sent, isNotEmpty, reason: 'while the clock moves the speaker is told where the song is');

    engine.clockMoves = false;
    engine.stuckAt = 5000;
    await some();
    link.sent.clear();
    await some();
    expect(link.sent, isEmpty);
    // Something else changes much later: the same old position is no jump.
    await Future<void>.delayed(const Duration(milliseconds: 2600));
    engine.emit(engine.state.copyWith(queueIndex: 3));
    await some();
    expect(link.sent, isEmpty);
    expect(PlaybackLog.lines.where((l) => l.contains('clock is not moving')), hasLength(1));

    // Still fading into the next song: no clock at all.
    engine.stuckAt = null;
    await some();
    expect(link.sent, isEmpty);

    engine.clockMoves = true;
    await some();
    expect(link.sent, isNotEmpty);
    await cast.stop();
  });

  test('the speaker is told when to fade: into a song the phone is fading into, and out of this one at its end', () async {
    final engine = _Engine()
      ..fadingInMs = 3000
      ..endFade = (atMs: 197000, overMs: 3000);
    final link = _Link();
    final cast = TvCastController(engine: engine, server: const ComputerSongs(), link: link, library: _Library(song), resendEvery: const Duration(hours: 1));
    await cast.start();
    final first = link.all.firstWhere((m) => m.$1 == TvTo.cast).$2;
    expect(first['fadeMs'], 3000);
    expect(first['fadeAtMs'], 197000);
    expect(first['fadeOverMs'], 3000);
    engine
      ..fadingInMs = 0
      ..endFade = null;
    link.backs.add(false);
    await Future<void>.delayed(Duration.zero);
    final later = link.all.lastWhere((m) => m.$1 == TvTo.castState).$2;
    expect(later.containsKey('fadeAtMs'), isFalse);
    await cast.stop();
  });

  test('connecting with a paused song: a TV stays on its home screen until it plays; a computer is told at once', () async {
    SharedPreferences.setMockInitialValues({});
    for (final tv in [true, false]) {
      final engine = _Engine();
      engine.state = engine.state.copyWith(isPlaying: false);
      final link = _Link();
      final library = _Library(song);
      final cast = TvCastController(
        engine: engine,
        server: const ComputerSongs(),
        link: link,
        library: library,
        resendEvery: const Duration(hours: 1),
        catalogue: tv ? TvCatalogue(library: library, engine: engine, server: const ComputerSongs(), link: link, bundled: () async => null) : null,
      );
      await cast.start();
      expect(link.songs, tv ? isEmpty : [5000]);
      engine.emit(engine.state.copyWith(isPlaying: true));
      await Future<void>.delayed(Duration.zero);
      expect(link.songs, [5000], reason: 'playing, it is told (once)');
      await cast.stop();
    }
  });

  test('a song edited while it plays: the TV is told the new title, without starting the song again', () async {
    final engine = _Engine();
    final link = _Link();
    final cast = TvCastController(engine: engine, server: const ComputerSongs(), link: link, library: _Library(song), resendEvery: const Duration(hours: 1));
    await cast.start();
    link.all.clear();
    engine.emit(engine.state.copyWith(title: 'New name'));
    await Future<void>.delayed(Duration.zero);
    expect(link.all.where((m) => m.$1 == TvTo.castInfo).single.$2['title'], 'New name');
    expect(link.all.map((m) => m.$1), isNot(contains(TvTo.cast)));
    await cast.stop();
  });

  test('lent to karaoke, the music says nothing to the TV until it is given back; the link stays', () async {
    final engine = _Engine();
    final link = _Link();
    final cast = TvCastController(engine: engine, server: const ComputerSongs(), link: link, library: _Library(song), resendEvery: const Duration(hours: 1));
    await cast.start();
    link.all.clear();
    cast.lend();
    expect(link.all.map((m) => m.$1), [TvTo.castStop, TvTo.ytStop, TvTo.unload]);
    link.all.clear();
    engine.emit(engine.state.copyWith(isPlaying: false));
    engine.emit(engine.state.copyWith(isPlaying: true));
    await Future<void>.delayed(Duration.zero);
    expect(link.all, isEmpty);
    cast.takeBack();
    expect(link.all.map((m) => m.$1), containsAllInOrder([TvTo.unload, TvTo.cast]));
    expect(cast.isOn, isTrue);
    await cast.stop();
  });

  test('after a break the song is sent again only if the TV no longer has it', () async {
    final engine = _Engine();
    final link = _Link();
    final cast = TvCastController(engine: engine, server: const ComputerSongs(), link: link, library: _Library(song), resendEvery: const Duration(hours: 1));
    await cast.start();
    expect(link.songs, [5000]);
    link.backs.add(false);
    await Future<void>.delayed(Duration.zero);
    expect(link.songs, [5000]);
    expect(link.sent, ['5000 true'], reason: 'only where it is');
    engine.state = engine.state.copyWith(positionSeconds: 42);
    link.backs.add(true);
    await Future<void>.delayed(Duration.zero);
    expect(link.songs, [5000, 42000]);
    await cast.stop();
  });

  test('casting: the TV is told the song and where it is; the phone goes silent; the remote asks the phone; stopping brings the sound back', () async {
    final tvPlayer = _CastPlayer();
    final tv = TvDisplayServer(
      engine: FakeKaraokeEngine(),
      store: SoundfontStore(folder: () async => throw UnimplementedError()),
      name: 'Living room',
      newPin: () => '1234',
      pollEvery: const Duration(milliseconds: 20),
      castPlayer: tvPlayer,
    );
    final port = await tv.start(port: 0);
    final link = await TvLink.connect('127.0.0.1', port, phoneName: 'Phone', pin: '1234');
    final engine = _Engine();
    final files = CastFileServer(_Library(song));
    final cast = TvCastController(engine: engine, server: files, link: link, library: _Library(song), resendEvery: const Duration(milliseconds: 100));
    Future<void> until(bool Function() ok) async {
      for (var i = 0; i < 100 && !ok(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(ok(), isTrue);
    }

    await cast.start();
    expect(engine.calls, contains('silent true'));
    await until(() => tvPlayer.calls.any((c) => c.startsWith('load')));
    expect(tvPlayer.calls.first, 'load http://127.0.0.1:${files.port}/cast/audio/1?k=${files.key} @5000 play');
    expect(tv.display.cast!.title, 'One');
    // The words arrive after, and the next song is got ready.
    await until(() => tv.display.castLines.length == 2);
    expect(tv.display.castLines.first, (1000, 'Hello there'));
    await until(() => tvPlayer.calls.any((c) => c.startsWith('preload')));
    expect(tvPlayer.calls.firstWhere((c) => c.startsWith('preload')), 'preload http://127.0.0.1:${files.port}/cast/audio/2?k=${files.key}');
    expect(tv.display.cast!.artUrl, 'http://127.0.0.1:${files.port}/cast/art/1?k=${files.key}');

    // Pause on the phone: the TV pauses.
    engine.emit(engine.state.copyWith(isPlaying: false, positionSeconds: 6));
    await until(() => !tvPlayer.playing);
    // The song stopped coming (the phone was asleep): the next word of the phone has it fetched again, from where it is.
    tvPlayer.broken = true;
    engine.emit(engine.state.copyWith(isPlaying: true, positionSeconds: 6));
    await until(() => tvPlayer.calls.contains('reload @6000 play'));
    engine.emit(engine.state.copyWith(isPlaying: false, positionSeconds: 6));
    // A jump on the phone: the TV moves.
    engine.emit(engine.state.copyWith(isPlaying: false, positionSeconds: 100));
    await until(() => tvPlayer.positionMs == 100000);
    // Another song: the TV loads it.
    engine.song = const PlayableSong(id: 7, title: 'Seven', artist: 'Band', album: 'A', filePath: '/m/seven.mp3');
    engine.emit(engine.state.copyWith(songId: 7, title: 'Seven', positionSeconds: 0, isPlaying: true));
    await until(() => tvPlayer.calls.any((c) => c.contains('/cast/audio/7')));
    expect(tv.display.cast!.title, 'Seven');

    // An internet or cloud song is given to the TV by its own address.
    engine.song = const PlayableSong.stream(url: 'https://cdn.example/a/b.mp3', title: 'Cloud song', imageUrl: 'https://cdn.example/a/b.jpg');
    engine.emit(engine.state.copyWith(songId: null, title: 'Cloud song', positionSeconds: 0, isPlaying: true));
    await until(() => tvPlayer.calls.any((c) => c.contains('cdn.example/a/b.mp3')));
    expect(tvPlayer.calls.last, 'load https://cdn.example/a/b.mp3 @0 play');
    expect(tv.display.cast!.artUrl, 'https://cdn.example/a/b.jpg');
    expect(tv.display.castLines, isEmpty, reason: 'no words to look up for an internet song');

    // The TV's remote asks the phone.
    tv.ask('toggle');
    tv.ask('next');
    tv.ask('seekForward');
    await until(() => engine.calls.contains('next') && engine.calls.contains('toggle'));
    expect(engine.calls, contains('seek 10'));

    await cast.stop();
    expect(engine.calls.last, 'silent false');
    await until(() => tv.display.phone == null);
    expect(tv.display.cast, isNull);
    expect(tvPlayer.calls, contains('stop'));
    await tv.stop();
  });
}
