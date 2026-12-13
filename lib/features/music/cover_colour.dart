/// The colour of a song's cover, for Now Playing to take on (Settings: Colours from the cover). The cover is read at a tiny size
/// and its most present lively colour is taken (a grey cover gives its own grey); it is kept for the next time.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// The colour of RGBA [pixels], made dark enough for white letters on it (null: nothing to go by).
Color? colourOfPixels(Uint8List pixels) {
  // Twelve hues, each weighed by how lively its pixels are; and the plain average, for a grey cover.
  final weight = List<double>.filled(12, 0);
  final sums = List.generate(12, (_) => [0.0, 0.0, 0.0]);
  var r0 = 0.0, g0 = 0.0, b0 = 0.0, n = 0;
  for (var i = 0; i + 3 < pixels.length; i += 4) {
    if (pixels[i + 3] < 128) continue;
    final r = pixels[i] / 255, g = pixels[i + 1] / 255, b = pixels[i + 2] / 255;
    r0 += r;
    g0 += g;
    b0 += b;
    n++;
    final hsv = HSVColor.fromColor(Color.fromARGB(255, pixels[i], pixels[i + 1], pixels[i + 2]));
    // Too dark or too pale says little of the cover's colour.
    final w = hsv.saturation * (hsv.value < 0.15 ? 0 : 1) * (hsv.saturation < 0.18 ? 0 : 1) * (0.5 + hsv.value / 2);
    if (w <= 0) continue;
    final at = (hsv.hue / 30).floor() % 12;
    weight[at] += w;
    sums[at][0] += r * w;
    sums[at][1] += g * w;
    sums[at][2] += b * w;
  }
  if (n == 0) return null;
  var best = 0;
  for (var i = 1; i < 12; i++) {
    if (weight[i] > weight[best]) best = i;
  }
  final Color picked;
  // Lively pixels on less than a tenth of the cover: it is a grey cover, and keeps its grey.
  if (weight[best] < n * 0.05) {
    picked = Color.fromARGB(255, (r0 / n * 255).round(), (g0 / n * 255).round(), (b0 / n * 255).round());
  } else {
    final w = weight[best];
    picked = Color.fromARGB(255, (sums[best][0] / w * 255).round().clamp(0, 255), (sums[best][1] / w * 255).round().clamp(0, 255), (sums[best][2] / w * 255).round().clamp(0, 255));
  }
  final hsl = HSLColor.fromColor(picked);
  return hsl.withLightness(hsl.lightness.clamp(0.22, 0.38)).withSaturation(math.min(hsl.saturation, 0.75)).toColor();
}

final _known = <String, Color?>{};

/// The cover's colour (null: no cover, or it cannot be read). [key] names the cover, so it is read once.
Future<Color?> coverColourOf(String key, ImageProvider image) async {
  if (_known.containsKey(key)) return _known[key];
  Color? colour;
  try {
    final done = Completer<ui.Image>();
    final stream = ResizeImage(image, width: 24, height: 24).resolve(ImageConfiguration.empty);
    late final ImageStreamListener listen;
    listen = ImageStreamListener((info, _) {
      if (!done.isCompleted) done.complete(info.image.clone());
      stream.removeListener(listen);
    }, onError: (e, _) {
      if (!done.isCompleted) done.completeError(e);
      stream.removeListener(listen);
    });
    stream.addListener(listen);
    final picture = await done.future.timeout(const Duration(seconds: 8));
    final bytes = await picture.toByteData(format: ui.ImageByteFormat.rawRgba);
    picture.dispose();
    if (bytes != null) colour = colourOfPixels(bytes.buffer.asUint8List());
  } catch (_) {}
  if (_known.length > 200) _known.remove(_known.keys.first);
  _known[key] = colour;
  return colour;
}

/// The colour of the cover at [path] (a file) or [url], behind the page: strongest at the top, gone by the middle.
class CoverTint extends StatefulWidget {
  const CoverTint({super.key, this.path, this.url, this.fileImage, this.read});

  final String? path;
  final String? url;

  /// Makes the picture of a file (null: files are not read, as in the web app).
  final ImageProvider Function(String path)? fileImage;

  /// Reads the colour (a test passes its own).
  final Future<Color?> Function(String key, ImageProvider image)? read;

  @override
  State<CoverTint> createState() => _CoverTintState();
}

class _CoverTintState extends State<CoverTint> {
  Color? _colour;
  String? _for;

  @override
  void initState() {
    super.initState();
    _look();
  }

  @override
  void didUpdateWidget(CoverTint old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path || old.url != widget.url) _look();
  }

  void _look() {
    final path = widget.fileImage == null ? null : widget.path, url = widget.url;
    final key = path ?? url;
    _for = key;
    if (key == null) {
      if (_colour != null) setState(() => _colour = null);
      return;
    }
    final ImageProvider image = path != null ? widget.fileImage!(path) : NetworkImage(url!);
    unawaited((widget.read ?? coverColourOf)(key, image).then((c) {
      if (mounted && _for == key && c != _colour) setState(() => _colour = c);
    }));
  }

  @override
  Widget build(BuildContext context) {
    final c = _colour;
    return IgnorePointer(
      child: AnimatedContainer(
        key: const Key('cover-tint'),
        duration: const Duration(milliseconds: 700),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [(c ?? Colors.transparent).withValues(alpha: c == null ? 0 : 0.85), (c ?? Colors.transparent).withValues(alpha: c == null ? 0 : 0.35), Colors.transparent],
            stops: const [0, 0.45, 0.85],
          ),
        ),
      ),
    );
  }
}
