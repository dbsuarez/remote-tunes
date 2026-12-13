import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';
import 'package:remote_tunes/features/player/server/player_library.dart';
import 'package:remote_tunes/features/tv/cast_file_server.dart';
import 'package:remote_tunes/features/tv/tv_display_server.dart';
import 'package:remote_tunes/features/tv/tv_karaoke_engine.dart';
import 'package:remote_tunes/features/tv/tv_log.dart';
import 'package:remote_tunes/features/tv/tv_protocol.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../karaoke/karaoke_session_test.dart' show FakeKaraokeEngine;

class _Library implements PlayerLibrary {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late File video;
  late TvDisplayServer tv;
  late CastFileServer files;
  late TvKaraokeEngine phone;

  setUp(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    dir = Directory.systemTemp.createTempSync('bgv');
    video = File('${dir.path}/clip.mp4')..writeAsBytesSync(Uint8List.fromList(List<int>.generate(5000, (i) => i % 200)));
    files = CastFileServer(_Library());
    await files.start();
    tv = TvDisplayServer(
      engine: FakeKaraokeEngine(),
      store: SoundfontStore(folder: () async => throw UnimplementedError()),
      name: 'TV',
      newPin: () => '1234',
      pollEvery: const Duration(milliseconds: 20),
    );
    final port = await tv.start(port: 0);
    phone = await TvKaraokeEngine.connect('127.0.0.1', port, phoneName: 'Phone', pin: '1234');
  });

  tearDown(() async {
    await phone.release();
    await tv.stop();
    await files.stop();
    dir.deleteSync(recursive: true);
  });

  Future<void> until(bool Function() ok) async {
    for (var i = 0; i < 150 && !ok(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(ok(), isTrue);
  }

  test('the file server hands out only a video it was asked to, with the key, as video', () async {
    final at = files.bgvAt(video.path);
    final base = 'http://127.0.0.1:${files.port}${at['path']}';
    expect((await http.get(Uri.parse(base))).statusCode, 403);
    final ok = await http.get(Uri.parse('$base?k=${files.key}'));
    expect(ok.statusCode, 200);
    expect(ok.headers['content-type'], 'video/mp4');
    expect(ok.bodyBytes.length, 5000);
    expect((await http.get(Uri.parse('http://127.0.0.1:${files.port}/cast/bgv/5?k=${files.key}'))).statusCode, 404);
    expect(files.bgvAt(video.path)['path'], at['path'], reason: 'the same file keeps its address');
  });

  test('streamed: the TV is given the address and plays from the phone', () async {
    phone.link.send(TvTo.bgv, {...files.bgvAt(video.path), 'name': 'clip.mp4', 'size': 5000, 'send': false});
    await until(() => tv.display.bgv != null);
    expect(tv.display.bgv, startsWith('http://127.0.0.1:${files.port}/cast/bgv/0?k='));
  });

  test('sent: the TV keeps a copy and plays that; none: the TV goes back to its own background', () async {
    phone.link.send(TvTo.bgv, {...files.bgvAt(video.path), 'name': 'clip.mp4', 'size': 5000, 'send': true});
    await until(() => tv.display.bgv != null && !tv.display.bgv!.startsWith('http'));
    expect(File(tv.display.bgv!).readAsBytesSync(), video.readAsBytesSync());
    phone.link.send(TvTo.bgv, const {});
    await until(() => tv.display.bgv == null);
  });

  test('a picture (BGP) behind the words on the phone shows on the TV too, as a picture, served as one', () async {
    final picture = File('${dir.path}/beach.jpg')..writeAsBytesSync(Uint8List.fromList([0xFF, 0xD8, 0xFF, ...List<int>.filled(300, 7)]));
    await phone.tellVideo(picture.path, picture: true);
    await until(() => tv.display.bgv != null);
    expect(tv.display.bgvPicture, isTrue);
    final got = await http.get(Uri.parse(tv.display.bgv!));
    expect(got.statusCode, 200);
    expect(got.headers['content-type'], 'image/jpeg');
    expect(got.bodyBytes, picture.readAsBytesSync());
    await phone.tellVideo(video.path);
    await until(() => tv.display.bgv != null && !tv.display.bgvPicture);
  });

  test('with Background on the TV off, nothing is sent and the TV keeps its own', () async {
    SharedPreferences.setMockInitialValues({'karaoke_tv_bgv': false});
    await phone.tellVideo(video.path);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(tv.display.bgv, isNull);
  });

  test('a problem on the TV is told to the phone as it happens, so the phone\'s log has it', () async {
    logProblem('playing the background video from the phone', 'PlatformException(VideoError, Source error)');
    await until(() => TvLog.instance.lines.any((l) => l.contains('heard note') && l.contains('Source error')));
  });

  test('a TV linked to itself is given the background by its file, with no copy and no address', () async {
    final self = await TvKaraokeEngine.connect('127.0.0.1', tv.port, phoneName: TvDisplayServer.selfName, pin: '1234', local: true);
    addTearDown(self.release);
    await self.tellVideo(video.path);
    await until(() => tv.display.bgv != null);
    expect(tv.display.bgv, video.path);
    final pic = File('${dir.path}/p.jpg')..writeAsBytesSync([1, 2, 3]);
    await self.tellVideo(pic.path, picture: true);
    await until(() => tv.display.bgv == pic.path);
    expect(tv.display.bgvPicture, isTrue);
  });
}
