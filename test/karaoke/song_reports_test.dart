import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/song_reports.dart';

void main() {
  test('reports are kept one a line in a text file, read back, and cleared', () async {
    final dir = Directory.systemTemp.createTempSync('reports');
    addTearDown(() => dir.deleteSync(recursive: true));
    final r = SongReports(folder: '${dir.path}/RemoteTunes');
    expect(await r.read(), isEmpty);
    await r.add(by: 'Ana', number: 145, title: 'Boom\tBoom', artist: 'Vengaboys', reason: 'Out of time', at: DateTime(2026, 12, 10, 20, 5));
    await r.add(by: 'Host', number: 7, title: 'Song', artist: '', reason: 'Wrong words');
    final all = await r.read();
    expect(all.length, 2);
    expect(all.first.number, 145);
    expect(all.first.title, 'Boom Boom', reason: 'tabs in a title cannot break the line');
    expect(all.first.when, '2026-12-10 20:05');
    expect(all.last.reason, 'Wrong words');
    await r.clear();
    expect(await r.read(), isEmpty);
  });
}
