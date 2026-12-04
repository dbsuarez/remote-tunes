import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory dir;
  final bytes = List<int>.generate(2000000, (i) => i % 251);
  final fingerprint = sha256.convert(bytes).toString();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    dir = await Directory.systemTemp.createTemp('rt_sf_');
  });
  tearDown(() => dir.delete(recursive: true));

  SoundfontStore store(Future<void> Function(String, File, void Function(double?)) download, {String? sha}) =>
      SoundfontStore(folder: () async => dir, download: download, sha256Of: sha ?? fingerprint);

  test('the download is kept when its fingerprint is right, and it becomes the choice', () async {
    final urls = <String>[];
    final s = store((url, to, progress) async {
      urls.add(url);
      progress(0.5);
      await to.writeAsBytes(bytes);
    });
    expect((await s.choice()).kind, SoundfontKind.bundled);
    final c = await s.downloadMuseScore((_) {});
    expect(c.kind, SoundfontKind.museScore);
    expect(urls, [museScoreUrl]);
    expect(await s.hasMuseScore(), isTrue);
    expect((await s.choice()).kind, SoundfontKind.museScore);
    await s.deleteMuseScore();
    expect(await s.hasMuseScore(), isFalse);
    expect((await s.choice()).kind, SoundfontKind.bundled);
  });

  test('a refused secure connection is tried again by the plain address, and the fingerprint decides', () async {
    final urls = <String>[];
    final s = store((url, to, progress) async {
      urls.add(url);
      if (url.startsWith('https')) throw const HandshakeException('Handshake error in client');
      await to.writeAsBytes(bytes);
    });
    await s.downloadMuseScore((_) {});
    expect(urls, [museScoreUrl, museScoreUrl.replaceFirst('https://', 'http://')]);
    expect(await s.hasMuseScore(), isTrue);
  });

  test('a file with the wrong fingerprint is thrown away and said so', () async {
    final s = store((url, to, progress) async => to.writeAsBytes(bytes), sha: 'abc');
    await expectLater(s.downloadMuseScore((_) {}), throwsA(isA<SoundfontException>().having((e) => e.message, 'message', contains('not the right one'))));
    expect(await s.hasMuseScore(), isFalse);
    expect(File('${(await s.museScoreFile()).path}.part').existsSync(), isFalse);
  });

  test('a download that fails leaves nothing behind', () async {
    final s = store((url, to, progress) async {
      await to.writeAsBytes([1, 2, 3]);
      throw const SocketException('gone');
    });
    await expectLater(s.downloadMuseScore((_) {}), throwsA(isA<SoundfontException>()));
    expect(await s.hasMuseScore(), isFalse);
  });
}
