import 'package:archive/archive.dart';
import 'package:flutter/services.dart';

import 'computer_server.dart';

/// The web player as it is carried inside the app: one zip made by `tool/pack_web_player.dart`. Its
/// pictures and sounds are the app's own, so they are not packed twice.
class BundledWebPlayer implements WebFiles {
  BundledWebPlayer._(this._zip, this._bundle);

  static const asset = 'assets/web_player/web_player.zip';

  final Archive _zip;
  final AssetBundle _bundle;

  /// Null when this build was made without the web player.
  static Future<BundledWebPlayer?> load([AssetBundle? bundle]) async {
    final from = bundle ?? rootBundle;
    try {
      final data = await from.load(asset);
      return BundledWebPlayer._(ZipDecoder().decodeBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes)), from);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<Uint8List?> read(String path) async {
    final file = _zip.findFile(path);
    if (file != null) return file.content;
    // The browser asks for `assets/assets/...`: that is the app's own `assets/...`.
    if (!path.startsWith('assets/assets/') || path.startsWith('assets/assets/web_player/')) return null;
    try {
      final data = await _bundle.load(Uri.decodeFull(path.substring('assets/'.length)));
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } catch (_) {
      return null;
    }
  }
}
