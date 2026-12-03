import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:remote_tunes/features/ambience/ambience_banner.dart';
import 'package:remote_tunes/features/ambience/ambience_controller.dart';
import 'package:remote_tunes/features/ambience/ambience_picture.dart';
import 'package:remote_tunes/features/ambience/ambience_remote.dart';
import 'package:remote_tunes/features/ambience/ambience_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ambience_controller_test.dart' show FakeEngine, FakeFiles, MemoryAmbienceStore;

/// A controller that shows what a controller phone would be sent.
class _WithPictures extends AmbienceController implements AmbiencePictures {
  _WithPictures() : super(engine: FakeEngine(), files: FakeFiles(), store: MemoryAmbienceStore());

  final sent = <String, ({ImageProvider image, double aspect})>{};

  @override
  ({ImageProvider image, double aspect})? pictureOf(String key) => sent[key];
}

Future<Uint8List> _png(int width, int height) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()), Paint()..color = const Color(0xFF336699));
  final image = await recorder.endRecording().toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

void main() {
  testWidgets('a big picture is sent as a small JPEG in the same shape', (tester) async {
    await tester.runAsync(() async {
      final small = await shrinkPicture(await _png(1400, 583));
      final decoded = img.decodeJpg(small)!;
      expect(decoded.width, ambienceSentPictureSide);
      expect(decoded.height, closeTo(300, 2));
      expect(small.length, lessThan(20000));
      // A tall background keeps its shape too.
      final tall = img.decodeJpg(await shrinkPicture(await _png(420, 1400)))!;
      expect(tall.height, ambienceSentPictureSide);
      expect(tall.width, closeTo(216, 2));
      // One that is small already is not made bigger.
      expect(img.decodeJpg(await shrinkPicture(await _png(200, 100)))!.width, 200);
    });
  });

  testWidgets('the phone that controls shows the banner and the background that were sent', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = _WithPictures();
    await c.load();
    final bytes = await tester.runAsync(() => _png(40, 20));
    final provider = MemoryImage(bytes!);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: AmbienceView(controls: c))));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('amb-banner-picture')), findsNothing);

    c.sent['Ready'] = (image: provider, aspect: 3);
    c.sent[ambienceBackgroundKey] = (image: provider, aspect: 0.5);
    c.setActive('white-noise', true).ignore();
    await tester.pumpAndSettle();
    // Nothing tells the view to look again until the controls change: that is what the poll does.
    c.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('amb-banner-picture')), findsOneWidget);
    await c.stop();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    c.dispose();
  });
}
