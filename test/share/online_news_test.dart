import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/share/mega_record.dart';
import 'package:remote_tunes/features/share/online_news.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'mega_fake.dart';

void main() {
  late Directory root;
  late MegaFake fake;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    root = Directory.systemTemp.createTempSync('news');
    fake = MegaFake.build({'DATA/a.kar': List.filled(1000, 1), 'MyKarMid/b.kar': [1, 2], 'BGV/v.mp4': List.filled(5000, 0)});
    await fake.serve();
  });
  tearDown(() async {
    await fake.close();
    root.deleteSync(recursive: true);
  });

  test('what is new online, videos left out; nothing new is null', () async {
    expect(await onlineNews(root: root.path, link: fake.link, api: fake.api), (files: 2, bytes: 1002));
    File('${root.path}/DATA/a.kar')
      ..createSync(recursive: true)
      ..writeAsBytesSync(List.filled(1000, 1));
    File('${root.path}/MyKarMid/b.kar')
      ..createSync(recursive: true)
      ..writeAsBytesSync([1, 2]);
    expect(await onlineNews(root: root.path, link: fake.link, api: fake.api), isNull);
    expect(await megaTaken(), containsPair('DATA/a.kar', 1700000000), reason: 'what is here is recorded, so a replaced one is seen');
  });

  test('no internet, or a folder gone: nothing to say', () async {
    fake.gone = true;
    expect(await onlineNews(root: root.path, link: fake.link, api: fake.api), isNull);
  });

  test('the check at start is on unless turned off', () async {
    expect(await onlineCheckOn(), isTrue);
    await setOnlineCheck(false);
    expect(await onlineCheckOn(), isFalse);
  });
}
