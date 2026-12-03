/// Making the playing phone's own pictures small enough to send to a controller.
library;

import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image/image.dart' as img;

/// The longest side a sent picture has.
const ambienceSentPictureSide = 720;

/// [bytes] (any picture the app can read) as a JPEG whose longest side is at most [maxSide].
Future<Uint8List> shrinkPicture(Uint8List bytes, {int maxSide = ambienceSentPictureSide}) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final description = await ui.ImageDescriptor.encoded(buffer);
  final scale = min(1.0, maxSide / max(description.width, description.height));
  final codec = await description.instantiateCodec(
    targetWidth: max(1, (description.width * scale).round()),
    targetHeight: max(1, (description.height * scale).round()),
  );
  final frame = await codec.getNextFrame();
  final image = frame.image;
  final raw = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  final width = image.width, height = image.height;
  image.dispose();
  codec.dispose();
  description.dispose();
  buffer.dispose();
  if (raw == null) throw StateError('The picture could not be read.');
  final rgb = img.Image.fromBytes(width: width, height: height, bytes: raw.buffer, numChannels: 4);
  return Uint8List.fromList(img.encodeJpg(rgb, quality: 72));
}
