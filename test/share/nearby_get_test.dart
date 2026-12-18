import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/share/nearby_get.dart';
import 'package:remote_tunes/features/share/share_files.dart';
import 'package:remote_tunes/features/share/share_nearby_screen.dart' show serveShare;
import 'package:remote_tunes/features/share/share_qr.dart';

void main() {
  late Directory phone, mine;
  late ShareQr qr;
  late Future<void> Function() stop;

  void put(Directory d, String rel, List<int> bytes, int when) => File('${d.path}/$rel')
    ..createSync(recursive: true)
    ..writeAsBytesSync(bytes)
    ..setLastModifiedSync(DateTime.fromMillisecondsSinceEpoch(when));

  Future<void> share() async {
    final files = shareFilesUnder(phone.path).values.toList()..sort((a, b) => a.rel.compareTo(b.rel));
    final list = {
      'name': 'Ana',
      'files': [for (var i = 0; i < files.length; i++) [i, files[i].rel, files[i].size, files[i].modified]],
    };
    final s = await serveShare([for (final f in files) '${phone.path}/${f.rel}'], () => list);
    stop = s.stop;
    qr = ShareQr(base: 'http://127.0.0.1:${s.port}', key: s.key, name: 'Ana');
  }

  setUp(() async {
    phone = Directory.systemTemp.createTempSync('phone_');
    mine = Directory.systemTemp.createTempSync('mine_');
    put(phone, 'DATA/songs.rtpack', [1, 2, 3], 1700000000000);
    put(phone, 'DATA/songs.rtidx', [4], 1700000000000);
    put(phone, 'BGV/a.mp4', [5, 5], 1700000000000);
    await share();
  });

  tearDown(() async {
    await stop();
    phone.deleteSync(recursive: true);
    mine.deleteSync(recursive: true);
  });

  test('the list comes with its key; without the right key, or with the phone gone, none', () async {
    final list = (await fetchShareList(qr))!;
    expect(list.name, 'Ana');
    expect(list.files.map((f) => f.rel), ['BGV/a.mp4', 'DATA/songs.rtidx', 'DATA/songs.rtpack']);
    expect(await fetchShareList(ShareQr(base: qr.base, key: 'bad', name: '')), isNull);
    await stop();
    expect(await fetchShareList(qr), isNull);
  });

  test('a copy fetches what is ticked with the other phone\'s times; again later only what changed', () async {
    var list = (await fetchShareList(qr))!;
    var todo = toFetch(list.files, shareFilesUnder(mine.path), {'DATA'});
    var r = await copyNearby(qr, list, todo, root: mine.path, onProgress: (_) {}).run;
    expect(r, (ok: 2, failed: 0));
    expect(File('${mine.path}/DATA/songs.rtpack').readAsBytesSync(), [1, 2, 3]);
    expect(File('${mine.path}/BGV/a.mp4').existsSync(), isFalse);
    expect(File('${mine.path}/DATA/songs.rtidx').lastModifiedSync().millisecondsSinceEpoch, 1700000000000);
    expect(toFetch(list.files, shareFilesUnder(mine.path), {'DATA'}), isEmpty, reason: 'up to date');

    put(phone, 'DATA/songs.rtidx', [9], 1700000099000);
    await stop();
    await share();
    list = (await fetchShareList(qr))!;
    todo = toFetch(list.files, shareFilesUnder(mine.path), {'DATA'});
    expect(todo.map((f) => f.rel), ['DATA/songs.rtidx']);
    r = await copyNearby(qr, list, todo, root: mine.path, onProgress: (_) {}).run;
    expect(r, (ok: 1, failed: 0));
    expect(File('${mine.path}/DATA/songs.rtidx').readAsBytesSync(), [9]);
  });
}
