import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/data/database/app_database.dart';
import 'package:remote_tunes/data/repositories/library_repository.dart';
import 'package:remote_tunes/data/repositories/settings_repository.dart';
import 'package:remote_tunes/features/backup/backup_models.dart';
import 'package:remote_tunes/features/backup/backup_screen.dart' show writeNewFile;
import 'package:remote_tunes/features/backup/backup_service.dart';
import 'package:remote_tunes/features/karaoke/karaoke_playlists.dart';
import 'package:remote_tunes/features/karaoke/party_rules.dart';
import 'package:remote_tunes/features/karaoke/karaoke_reservations.dart';
import 'package:remote_tunes/features/library/import_service.dart';
import 'package:remote_tunes/features/youtube/youtube_lists.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  final open = <AppDatabase>[];
  tearDown(() async {
    for (final db in open) {
      await db.close();
    }
    open.clear();
  });

  ({AppDatabase db, LibraryRepository library, BackupService service}) phone() {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    open.add(db);
    return (
      db: db,
      library: LibraryRepository(db),
      service: BackupService(db: db, settings: SettingsRepository(db), exclusions: MemoryExclusionStore(), copiedSongsDir: '', prefs: SharedPreferences.getInstance),
    );
  }

  String lists(List<YtList> l) => jsonEncode({'lists': [for (final x in l) x.toJson()]});

  test('Tube-oke lists, karaoke playlists, keys and party settings go to another phone, secrets do not', () async {
    SharedPreferences.setMockInitialValues({
      'rt.youtube.lists': lists(const [YtList(name: 'Mine', videos: ['aaaaaaaaaaa', 'bbbbbbbbbbb'])]),
      'rt.youtube.titles': jsonEncode({'aaaaaaaaaaa': ['Song A', 'Ann']}),
      'rt.youtube.key': 'SECRET',
      'freesound_key': 'SECRET',
      'tv_tokens': ['SECRET'],
      'karaoke_playlists': jsonEncode([{'id': 'x', 'name': 'Duets', 'songs': ['/k/1.mid', '/k/2.mid']}]),
      'party_key_memory': jsonEncode({'song:/k/1.mid': {'k': -2, 't': 1.0}}),
      'party_limit': 5,
      'party_bgv_last': '/v/a.mp4',
      'karaoke_volume': 0.5,
    });
    final bytes = (await phone().service.create()).encode();
    final data = BackupData.decode(bytes);
    expect(jsonEncode(data.toJson()), isNot(contains('SECRET')));
    expect(data.prefs.keys, isNot(contains('party_bgv_last')));

    // The other phone has a list of that name with another video, and a key of its own.
    SharedPreferences.setMockInitialValues({
      'rt.youtube.lists': lists(const [YtList(name: 'Mine', videos: ['ccccccccccc', 'aaaaaaaaaaa'])]),
      'karaoke_playlists': jsonEncode([{'id': 'y', 'name': 'duets', 'songs': ['/k/2.mid', '/k/3.mid']}]),
      'party_key_memory': jsonEncode({'song:/k/1.mid': {'k': 4, 't': 1.0}}),
    });
    final other = phone();
    final report = await other.service.restore(data);
    expect(report.listsRestored, 2);
    final prefs = await SharedPreferences.getInstance();
    expect(ytListsFrom(prefs.getString('rt.youtube.lists')).single.videos, ['ccccccccccc', 'aaaaaaaaaaa', 'bbbbbbbbbbb'], reason: 'joined, nothing lost');
    expect(prefs.getString('rt.youtube.titles'), contains('Song A'));
    final karaoke = KaraokePlaylists();
    await karaoke.load();
    expect(karaoke.lists.single.songs, ['/k/2.mid', '/k/3.mid', '/k/1.mid']);
    expect(prefs.getString('party_key_memory'), contains('4'), reason: "this phone's own key stays");
    final rules = PartyRules(reservations: KaraokeReservations());
    await rules.load();
    expect(rules.limit, 5);
    expect(prefs.getDouble('karaoke_volume'), 0.5);
    // Again: nothing is done twice.
    expect((await other.service.restore(data)).listsRestored, 0);
  });

  test('without settings only the lists come back, and without playlists none are put in', () async {
    SharedPreferences.setMockInitialValues({'party_limit': 5, 'rt.youtube.lists': lists(const [YtList(name: 'L', videos: ['aaaaaaaaaaa'])])});
    final from = phone();
    expect((await from.service.create(activity: false)).prefs.keys, ['party_limit']);
    expect((await from.service.create(activity: false, settings: false)).prefs, isEmpty);
    final data = BackupData.decode((await from.service.create()).encode());
    SharedPreferences.setMockInitialValues({});
    await phone().service.restore(data, includeSettings: false);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt('party_limit'), isNull);
    expect(prefs.getString('rt.youtube.lists'), isNotNull);
  });

  test('the genre, year, composer and album artist edited for many songs go along', () async {
    SharedPreferences.setMockInitialValues({});
    final a = phone(), b = phone();
    final id = await a.library.addSong(title: 'S', artist: 'A', album: 'B', filePath: '/m/s.mp3', durationSeconds: 200, fileSizeBytes: 1);
    await a.library.updateGroupInfo([id], {'genre': 'OPM', 'year': 1994, 'albumArtist': 'Various', 'composer': 'C'});
    await b.library.addSong(title: 'S', artist: 'A', album: 'B', filePath: '/m/s.mp3', durationSeconds: 200, fileSizeBytes: 1);
    final data = BackupData.decode((await a.service.create()).encode());
    expect((await b.service.restore(data)).infoRestored, 1);
    final row = await b.db.customSelect('SELECT genre, year, album_artist, composer, info_edited FROM songs').getSingle();
    expect(row.data, {'genre': 'OPM', 'year': 1994, 'album_artist': 'Various', 'composer': 'C', 'info_edited': 1});
    expect((await b.service.restore(data)).infoRestored, 0);
  });

  test('a restore that breaks off leaves the library as it was', () async {
    SharedPreferences.setMockInitialValues({});
    final a = phone(), b = phone();
    for (final p in [a, b]) {
      await p.library.addSong(title: 'S', artist: 'A', album: 'B', filePath: '/m/s.mp3', durationSeconds: 200, fileSizeBytes: 1);
    }
    await a.db.customStatement('UPDATE songs SET favorite = 1, play_count = 3');
    final id = await a.library.createPlaylist('Party');
    await a.library.addToPlaylist(id, [1]);
    final data = await a.service.create();
    await b.db.customStatement('DROP TABLE playlist_songs');
    await expectLater(b.service.restore(data), throwsA(anything));
    final row = await b.db.customSelect('SELECT favorite, play_count FROM songs').getSingle();
    expect(row.data, {'favorite': 0, 'play_count': 0});
  });

  test('a save that fails leaves no half file', () async {
    final dir = Directory.systemTemp.createTempSync('bk');
    addTearDown(() => dir.deleteSync(recursive: true));
    await expectLater(writeNewFile('${dir.path}/gone', 'a.rtbackup', Uint8List(3)), throwsA(isA<FileSystemException>()));
    expect(dir.listSync(), isEmpty);
    final ok = await writeNewFile(dir.path, 'a.rtbackup', Uint8List(3));
    expect(ok.lengthSync(), 3);
  });
}
