import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/guest_sounds.dart';

void main() {
  test('a guest sound is the owner\'s own file when there is one, else the app\'s, copied out once', () async {
    final dir = Directory.systemTemp.createTempSync('guest_sounds');
    addTearDown(() => dir.deleteSync(recursive: true));
    final own = Directory('${dir.path}/own')..createSync();
    final temp = Directory('${dir.path}/temp')..createSync();
    File('${own.path}/boo.wav').writeAsBytesSync([1, 2, 3]);
    final asked = <String>[];
    final sounds = GuestSounds(folder: own.path, temp: () async => temp, asset: (k) async {
      asked.add(k);
      return ByteData.sublistView(Uint8List.fromList([9, 9]));
    });
    expect(await sounds.fileFor('boo'), '${own.path}/boo.wav');
    final cheer = await sounds.fileFor('cheer');
    expect(File(cheer!).readAsBytesSync(), [9, 9]);
    expect(await sounds.fileFor('cheer'), cheer);
    expect(asked, ['assets/party_sounds/cheer.mp3']);
  });

  test('the app has its three sounds', () {
    for (final s in ['cheer', 'applause', 'boo']) {
      expect(File('assets/party_sounds/$s.mp3').lengthSync(), greaterThan(5000));
    }
  });
}
