import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/soundfont_store.dart';
import 'package:remote_tunes/features/karaoke/tar_extract.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One tar entry: a 512-byte header, the data, and padding to 512.
List<int> entry(String name, List<int> data, {int type = 0x30}) {
  final h = Uint8List(512);
  h.setRange(0, name.length, utf8.encode(name));
  final size = data.length.toRadixString(8).padLeft(11, '0');
  h.setRange(124, 124 + size.length, ascii.encode(size));
  h[156] = type;
  return [...h, ...data, ...List.filled((512 - data.length % 512) % 512, 0)];
}

List<int> tarGz(List<List<int>> entries) => gzip.encode([...entries.expand((e) => e), ...List.filled(1024, 0)]);

void main() {
  late Directory dir;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    dir = await Directory.systemTemp.createTemp('rt_tar_');
  });
  tearDown(() => dir.delete(recursive: true));

  final big = List<int>.generate(1500000, (i) => (i * 7) % 251);

  test('the wanted file is taken out of the archive, whatever comes before and after it', () async {
    final archive = File('${dir.path}/a.tgz')
      ..writeAsBytesSync(tarGz([
        entry('font-3.1/', const [], type: 0x35),
        entry('font-3.1/Other.sf2', List.filled(700, 9)),
        entry('font-3.1/Wanted.sf2', big),
        entry('font-3.1/README', utf8.encode('read me')),
      ]));
    final out = File('${dir.path}/out.sf2');
    final seen = <double>[];
    await extractTarGzEntry(archive, 'Wanted.sf2', out, progress: seen.add);
    expect(sha256.convert(out.readAsBytesSync()), sha256.convert(big));
    expect(seen.last, 1.0);
  });

  test('an entry that is not there is said so', () async {
    final archive = File('${dir.path}/a.tgz')..writeAsBytesSync(tarGz([entry('x/One', const [1, 2, 3])]));
    await expectLater(extractTarGzEntry(archive, 'Wanted.sf2', File('${dir.path}/o')), throwsA(isA<TarException>()));
  });

  test('a font that is offered in an archive is downloaded, taken out, checked and chosen; the archive is deleted', () async {
    final tgz = tarGz([entry('d/FluidR3_GM.sf2', big), entry('d/FluidR3_GS.sf2', List.filled(50, 1))]);
    final s = SoundfontStore(
      folder: () async => dir,
      sha256Of: sha256.convert(big).toString(),
      download: (url, to, progress) async {
        expect(url, fluidR3StereoFont.url);
        progress(0.5);
        await to.writeAsBytes(tgz);
      },
    );
    final progress = <double?>[];
    final c = await s.downloadFont(fluidR3StereoFont, progress.add);
    expect(c.kind, SoundfontKind.fluidR3Stereo);
    expect(await s.hasFont(fluidR3StereoFont), isTrue);
    expect(dir.listSync().map((e) => e.uri.pathSegments.last), ['FluidR3_GM.sf2'], reason: 'no archive or part file is left');
    expect(progress.whereType<double>().last, closeTo(1.0, 1e-9));
    expect((await s.choice()).kind, SoundfontKind.fluidR3Stereo);
  });

  test('something that is not an archive leaves nothing behind', () async {
    final s = SoundfontStore(folder: () async => dir, download: (url, to, progress) async => to.writeAsBytes(List.filled(2000000, 7)));
    await expectLater(s.downloadFont(fluidR3StereoFont, (_) {}), throwsA(isA<SoundfontException>()));
    expect(dir.listSync(), isEmpty);
  });
}
