import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/data/database/app_database.dart';
import 'package:remote_tunes/data/repositories/library_repository.dart';
import 'package:remote_tunes/features/library/loudness_meter.dart';

class _Meter implements LoudnessMeter {
  _Meter(this.answers);
  final Map<String, double?> answers;
  final asked = <String>[];

  @override
  Future<double?> measure(String path) async {
    asked.add(path);
    return answers[path];
  }
}

void main() {
  group('the gain', () {
    test('turns a loud song down to the reference and a quiet one up (the player never turns up)', () {
      expect(gainForLoudness(-18), 0);
      expect(gainForLoudness(-9.5), -8.5);
      expect(gainForLoudness(-23.456), 5.46);
    });
  });

  group('the job', () {
    final songs = [(id: 1, path: '/m/a.mp3'), (id: 2, path: '/m/b.mp3'), (id: 3, path: '/m/c.mp3'), (id: 4, path: '/m/gone.mp3')];

    test('measures each song, keeps the gains, and counts those it could not read', () async {
      final meter = _Meter({'/m/a.mp3': -10.0, '/m/b.mp3': null, '/m/c.mp3': -20.0});
      final saved = <int, double>{};
      final steps = <int>[];
      final r = await measureLoudness(
        songs: songs,
        meter: meter,
        save: (id, db) async => saved[id] = db,
        onProgress: (p) => steps.add(p.done),
        exists: (path) async => !path.contains('gone'),
      );
      expect(saved, {1: -8.0, 3: 2.0});
      expect((r.measured, r.failed, r.stopped), (2, 2, false));
      expect(meter.asked, isNot(contains('/m/gone.mp3')), reason: 'a missing file is not even asked');
      expect(steps.last, 4);
    });

    test('can be stopped between songs; what is done is kept', () async {
      final meter = _Meter({'/m/a.mp3': -10.0, '/m/b.mp3': -12.0, '/m/c.mp3': -14.0});
      final saved = <int, double>{};
      var stop = false;
      final r = await measureLoudness(
        songs: songs,
        meter: meter,
        save: (id, db) async {
          saved[id] = db;
          stop = true;
        },
        stopped: () => stop,
        exists: (_) async => true,
      );
      expect(saved.keys, [1]);
      expect(r.stopped, isTrue);
      expect(r.measured, 1);
    });

    test('a meter that throws does not stop the rest', () async {
      final meter = _ThrowingMeter();
      final saved = <int>[];
      final r = await measureLoudness(songs: songs, meter: meter, save: (id, _) async => saved.add(id), exists: (_) async => true);
      expect(saved, [2, 3, 4]);
      expect(r.failed, 1);
    });

    test('a NaN or infinite answer is not kept', () async {
      final meter = _Meter({'/m/a.mp3': double.nan, '/m/b.mp3': double.negativeInfinity});
      final saved = <int>[];
      final r = await measureLoudness(songs: songs.take(2).toList(), meter: meter, save: (id, _) async => saved.add(id), exists: (_) async => true);
      expect(saved, isEmpty);
      expect(r.failed, 2);
    });
  });

  group('the songs to measure', () {
    late AppDatabase db;
    late LibraryRepository repo;
    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      repo = LibraryRepository(db);
    });
    tearDown(() => db.close());

    Future<int> add(String title) => repo.addSong(
        title: title, artist: 'A', album: 'B', filePath: '/m/$title.mp3', durationSeconds: 100, fileSizeBytes: 10);

    test('only songs without a gain, no audiobooks; a saved gain takes the song out', () async {
      final tagged = await add('tagged');
      final bare = await add('bare');
      final book = await add('book');
      await repo.updateSongTags(tagged, replayGainDb: -6);
      await repo.setAudiobook([book], true);
      expect([for (final s in await repo.songsWithoutGain()) s.id], [bare]);
      await repo.updateSongTags(bare, replayGainDb: -3);
      expect(await repo.songsWithoutGain(), isEmpty);
      expect((await repo.songById(bare))!.replayGainDb, -3);
    });
  });

  group('measured as it plays', () {
    test('a song with no loudness is measured once, in the background, the first time it plays; with even loudness off, nothing', () async {
      final dir = Directory.systemTemp.createTempSync('asplays');
      addTearDown(() => dir.deleteSync(recursive: true));
      final loud = File('${dir.path}/loud.mp3')..writeAsStringSync('x');
      final tagged = File('${dir.path}/tagged.mp3')..writeAsStringSync('x');
      final meter = _Meter({loud.path: -9.5, tagged.path: -9.5});
      final songs = <int, ({String? path, double? gainDb})>{
        1: (path: loud.path, gainDb: null),
        2: (path: tagged.path, gainDb: -3.0),
        3: (path: 'https://radio.example/stream', gainDb: null),
        4: (path: '${dir.path}/gone.mp3', gainDb: null),
      };
      final saved = <int, double>{};
      var on = true;
      final plays = LoudnessAsItPlays(
        meter: meter,
        songOf: (id) async => songs[id],
        save: (id, db) async => saved[id] = db,
        enabled: () => on,
      );
      await Future.wait([plays.started(1), plays.started(1), plays.started(2), plays.started(3), plays.started(4)]);
      expect(saved, {1: -8.5});
      expect(meter.asked, [loud.path], reason: 'once; not a song that has its loudness, a stream or a file that is gone');
      await plays.started(1);
      expect(meter.asked, hasLength(1), reason: 'not again');
      on = false;
      songs[5] = (path: loud.path, gainDb: null);
      await plays.started(5);
      expect(meter.asked, hasLength(1), reason: 'the switch off: nothing measured');
    });
  });
}

class _ThrowingMeter implements LoudnessMeter {
  @override
  Future<double?> measure(String path) async {
    if (path.contains('a.mp3')) throw StateError('no');
    return -18;
  }
}
