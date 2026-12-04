import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/controller/controller_client.dart';
import 'package:remote_tunes/features/controller/remote_art.dart';
import 'package:remote_tunes/features/player/local_session.dart';

void main() {
  ImageProvider? shown(WidgetTester tester) => tester.widgetList<Image>(find.byType(Image)).firstOrNull?.image;

  testWidgets('the cover of an internet song is loaded from its link, on this phone', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: LocalArt(path: null, url: 'https://pub-1.r2.dev/art/a.jpg', size: 100)));
    final image = shown(tester);
    expect(image, isA<ResizeImage>());
    expect(((image! as ResizeImage).imageProvider as NetworkImage).url, 'https://pub-1.r2.dev/art/a.jpg');
  });

  testWidgets('a file cover wins over a link, and with neither it is the plain cover', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: LocalArt(path: '/art/1.jpg', url: 'https://x.dev/a.jpg', size: 100)));
    expect(((shown(tester)! as ResizeImage).imageProvider), isA<FileImage>());
    await tester.pumpWidget(const MaterialApp(home: LocalArt(path: null, url: null, size: 100)));
    expect(((shown(tester)! as ResizeImage).imageProvider), isA<AssetImage>(), reason: 'the plain cover, no picture from anywhere');
  });

  testWidgets('the same on the phone that controls: a song with no library id shows the link', (tester) async {
    final client = ControllerClient();
    await tester.pumpWidget(MaterialApp(home: RemoteArt(client: client, songId: null, url: 'https://pub-1.r2.dev/art/a.jpg', size: 100)));
    expect(((shown(tester)! as ResizeImage).imageProvider as NetworkImage).url, 'https://pub-1.r2.dev/art/a.jpg');
    await tester.pumpWidget(MaterialApp(home: RemoteArt(client: client, songId: null, size: 100)));
    expect(((shown(tester)! as ResizeImage).imageProvider), isA<AssetImage>());
  });
}
