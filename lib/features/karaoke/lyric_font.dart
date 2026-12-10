/// The font of the words on the karaoke stage: the original (the phone's own), or one of the fonts the owner put in
/// RemoteTunes/Fonts (`.ttf`, `.otf`). The fonts are read from that folder when needed; none is shipped in the app.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

const defaultFontFolder = '/storage/emulated/0/RemoteTunes/Fonts';

/// Where the fonts are (tests point it at a temp folder).
String lyricFontFolder = defaultFontFolder;

/// The file name of the font chosen; missing or empty is the original font.
const karaokeLyricFontKey = 'karaoke_lyric_font';

class LyricFont {
  LyricFont._();

  /// The family the words are drawn in now (null: the original). The stage listens, so a change shows at once.
  static final ValueNotifier<String?> family = ValueNotifier(null);

  static final _loaded = <String, String>{};

  /// The font files in the folder, by name.
  static List<String> files() {
    try {
      final dir = Directory(lyricFontFolder);
      if (!dir.existsSync()) return const [];
      return [
        for (final e in dir.listSync(followLinks: false))
          if (e is File && const ['ttf', 'otf'].contains(e.path.split('.').last.toLowerCase())) e.uri.pathSegments.last,
      ]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    } catch (_) {
      // Not to be read, or a browser (which has no folders).
      return const [];
    }
  }

  /// The name shown for a font file: without its extension.
  static String labelOf(String file) {
    final dot = file.lastIndexOf('.');
    return dot > 0 ? file.substring(0, dot) : file;
  }

  /// Makes the font of [file] known to Flutter (once) and gives its family; null when it cannot be read.
  static Future<String?> familyOf(String file) async {
    final known = _loaded['$lyricFontFolder/$file'];
    if (known != null) return known;
    try {
      final bytes = await File('$lyricFontFolder/$file').readAsBytes();
      final name = 'rt-lyric-${file.hashCode.toUnsigned(20)}-${bytes.length}';
      final loader = FontLoader(name)..addFont(Future.value(ByteData.view(Uint8List.fromList(bytes).buffer)));
      await loader.load();
      return _loaded['$lyricFontFolder/$file'] = name;
    } catch (_) {
      return null;
    }
  }

  static Future<String> chosen() async {
    try {
      return (await SharedPreferences.getInstance()).getString(karaokeLyricFontKey) ?? '';
    } catch (_) {
      return '';
    }
  }

  /// Reads the choice and makes the stage use it (the original when there is none or the file is gone).
  static Future<void> ensureLoaded() async {
    final choice = await chosen();
    family.value = choice.isEmpty || !files().contains(choice) ? null : await familyOf(choice);
  }

  static Future<void> choose(String file) async {
    try {
      await (await SharedPreferences.getInstance()).setString(karaokeLyricFontKey, file);
    } catch (_) {}
    await ensureLoaded();
  }
}

/// What the owner sees as the current choice.
Future<String> lyricFontLabel() async {
  final c = await LyricFont.chosen();
  return c.isEmpty || !LyricFont.files().contains(c) ? 'Original' : LyricFont.labelOf(c);
}

/// A choice of the original font or one of the fonts of the folder, each shown in its own letters.
Future<void> showLyricFontDialog(BuildContext context) async {
  final current = await LyricFont.chosen();
  if (!context.mounted) return;
  final files = LyricFont.files();
  final families = {for (final f in files) f: LyricFont.familyOf(f)};
  final picked = await showDialog<String>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: const Text('Lyrics font'),
      children: [
        ListTile(
          key: const Key('font-original'),
          leading: Icon(current.isEmpty ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded),
          title: const Text('Original'),
          subtitle: const Text('Boom Boom 123', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20)),
          onTap: () => Navigator.pop(ctx, ''),
        ),
        for (final f in files)
          FutureBuilder<String?>(
            future: families[f],
            builder: (_, snap) => ListTile(
              key: Key('font-$f'),
              leading: Icon(current == f ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded),
              title: Text(LyricFont.labelOf(f)),
              subtitle: Text('Boom Boom 123', style: TextStyle(fontFamily: snap.data, fontSize: 22)),
              onTap: () => Navigator.pop(ctx, f),
            ),
          ),
        if (files.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('Put fonts (.ttf or .otf) in RemoteTunes/Fonts to choose them here.')),
      ],
    ),
  );
  if (picked != null) await LyricFont.choose(picked);
}
