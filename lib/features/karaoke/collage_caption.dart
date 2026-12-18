/// The text under a party's photo collage (the setting *Text on the collage*): a dark strip below the pictures, so no face is
/// covered, with the song in large letters, who sang it under it, and on the right the app's name and the date. Drawn with the
/// phone's own fonts (any language's letters), then made a JPEG again away from the screen.
library;

import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:image/image.dart' as img;

/// What the strip says: each line that is null is left out. All null: no strip.
typedef CollageCaption = ({String? song, String? singer, DateTime? at, String? app});

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "14 Dec 2026 · 8:05 PM".
String collageDate(DateTime at) {
  final h = at.hour % 12 == 0 ? 12 : at.hour % 12;
  return '${at.day} ${_months[at.month - 1]} ${at.year} · $h:${at.minute.toString().padLeft(2, '0')} ${at.hour < 12 ? 'AM' : 'PM'}';
}

bool _empty(CollageCaption c) =>
    (c.song?.trim().isEmpty ?? true) && (c.singer?.trim().isEmpty ?? true) && c.at == null && (c.app?.trim().isEmpty ?? true);

/// [jpg] with the strip of [caption] under it (as it was when there is nothing to say, or it cannot be read).
Future<Uint8List> captionCollage(Uint8List jpg, CollageCaption caption) async {
  if (_empty(caption)) return jpg;
  final codec = await ui.instantiateImageCodec(jpg);
  final picture = (await codec.getNextFrame()).image;
  codec.dispose();
  final w = picture.width.toDouble();
  // Everything is sized from the width, so the strip looks the same on any collage.
  final u = w / 100;
  final pad = 3.2 * u;

  TextPainter text(String s, double size, Color color, {FontWeight weight = FontWeight.w700, double? max, double spacing = 0}) =>
      TextPainter(
        text: TextSpan(
          text: s,
          style: TextStyle(fontFamily: 'AppRoboto', fontSize: size, color: color, fontWeight: weight, letterSpacing: spacing, height: 1.15),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: max ?? double.infinity);

  const pink = Color(0xFFFF4FA3);
  const dim = Color(0xB3FFFFFF);
  final right = <TextPainter>[
    if (caption.app?.trim().isNotEmpty ?? false) text(caption.app!.trim().toUpperCase(), 2.6 * u, pink, weight: FontWeight.w900, spacing: 0.5 * u, max: 40 * u),
    if (caption.at != null) text(collageDate(caption.at!), 2.3 * u, dim, weight: FontWeight.w500),
  ];
  final rightWidth = right.isEmpty ? 0.0 : right.map((t) => t.width).reduce((a, b) => a > b ? a : b);
  final leftMax = w - 2 * pad - (right.isEmpty ? 0 : rightWidth + 3 * u);
  final left = <TextPainter>[
    if (caption.song?.trim().isNotEmpty ?? false) text(caption.song!.trim(), 4.4 * u, const Color(0xFFFFFFFF), weight: FontWeight.w800, max: leftMax),
    if (caption.singer?.trim().isNotEmpty ?? false) text('Sung by ${caption.singer!.trim()}', 2.8 * u, dim, weight: FontWeight.w600, max: leftMax),
  ];
  double tall(List<TextPainter> ts) => ts.isEmpty ? 0 : ts.fold(0.0, (a, t) => a + t.height) + (ts.length - 1) * 0.6 * u;
  final strip = (tall(left) > tall(right) ? tall(left) : tall(right)) + 2 * pad;

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final h = picture.height.toDouble();
  canvas.drawImage(picture, Offset.zero, Paint());
  final band = Rect.fromLTWH(0, h, w, strip);
  canvas.drawRect(band, Paint()..shader = ui.Gradient.linear(band.topLeft, band.bottomRight, const [Color(0xFF1B1024), Color(0xFF0E1620)]));
  // A thin line of the party's colours between the pictures and the text.
  final line = Rect.fromLTWH(0, h, w, 0.5 * u);
  canvas.drawRect(line, Paint()..shader = ui.Gradient.linear(line.topLeft, line.topRight, const [Color(0xFFFF4FA3), Color(0xFF7C4DFF), Color(0xFF00BCD4)], const [0, 0.5, 1]));

  var y = h + pad + (strip - 2 * pad - tall(left)) / 2;
  for (final t in left) {
    t.paint(canvas, Offset(pad, y));
    y += t.height + 0.6 * u;
  }
  y = h + pad + (strip - 2 * pad - tall(right)) / 2;
  for (final t in right) {
    t.paint(canvas, Offset(w - pad - t.width, y));
    y += t.height + 0.6 * u;
  }

  final out = await recorder.endRecording().toImage(picture.width, (h + strip).ceil());
  picture.dispose();
  final rgba = await out.toByteData(format: ui.ImageByteFormat.rawRgba);
  final width = out.width, height = out.height;
  out.dispose();
  if (rgba == null) return jpg;
  return compute(_jpegOf, (rgba.buffer.asUint8List(), width, height));
}

Uint8List _jpegOf((Uint8List, int, int) a) =>
    img.encodeJpg(img.Image.fromBytes(width: a.$2, height: a.$3, bytes: a.$1.buffer, numChannels: 4, order: img.ChannelOrder.rgba), quality: 88);
