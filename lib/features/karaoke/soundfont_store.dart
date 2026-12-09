/// The sounds for the karaoke player (soundfonts): the one that comes with the app, a larger one that is downloaded
/// when the owner asks, or one of their own files. What was chosen is remembered.
library;

import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'tar_extract.dart';

/// The soundfont inside the app (GeneralUser GS, free to use in programs; see its licence file beside it).
const bundledSoundfontAsset = 'assets/soundfonts/GeneralUser-GS.sf2';

/// The larger one: MuseScore General (MIT licence), the compressed `.sf3` of about 40 MB.
const museScoreUrl = 'https://ftp.osuosl.org/pub/musescore/soundfont/MuseScore_General/MuseScore_General.sf3';
const museScoreFileName = 'MuseScore_General.sf3';

/// The file never changes (it is from 2020), so its fingerprint is known. A phone that cannot make the secure connection
/// to that server (its list of trusted certificates is too old) fetches it by the plain address, and the fingerprint
/// shows it is the right file.
const museScoreSha256 = '5b85b6c2c61d10b2b91cddd41efcce7b25cd31c8271d511c73afafbef20b6fa3';

/// A soundfont that is downloaded when the owner asks.
class DownloadableFont {
  const DownloadableFont({
    required this.kind,
    required this.name,
    required this.blurb,
    required this.url,
    required this.fileName,
    required this.sha256,
    this.plainFallback = false,
    this.archiveEntry,
  });

  final SoundfontKind kind;
  final String name;
  final String blurb;
  final String url;
  final String fileName;

  /// The fingerprint the file must have.
  final String sha256;

  /// Fetched by the plain address when the phone refuses the secure one.
  final bool plainFallback;

  /// The address is a `.tar.gz`, and the font is the file in it with this name (the fingerprint is the font's).
  final String? archiveEntry;
}

/// FluidR3 GM (the classic General MIDI bank, in the compact mono `.sf3` that MuseScore ships; a free licence that allows
/// passing it on).
const fluidR3Font = DownloadableFont(
  kind: SoundfontKind.fluidR3,
  name: 'FluidR3 GM',
  blurb: 'The classic General MIDI sound. Compact: about 15 MB.',
  url: 'https://github.com/musescore/MuseScore/raw/2.1/share/sound/FluidR3Mono_GM.sf3',
  fileName: 'FluidR3Mono_GM.sf3',
  sha256: 'cfcd66d89e8386823400eca64934b14fbea7bf48ba1f00d21189af1262794ec2',
);

/// MuseScore General, as above (the constants of its address and fingerprint).
const museScoreFont = DownloadableFont(
  kind: SoundfontKind.museScore,
  name: 'MuseScore General',
  blurb: 'A fuller sound. A download of about 40 MB.',
  url: museScoreUrl,
  fileName: museScoreFileName,
  sha256: museScoreSha256,
  plainFallback: true,
);

/// FluidR3 GM, the full stereo bank (about 140 MB). It is only offered inside Debian's source archive of the font (a
/// `.tar.gz` of about 135 MB, kept for as long as Debian uses it), so the font is taken out of it as it is read.
const fluidR3StereoFont = DownloadableFont(
  kind: SoundfontKind.fluidR3Stereo,
  name: 'FluidR3 GM (full, stereo)',
  blurb: 'The full stereo bank. A download of about 135 MB, which then takes about 140 MB on the phone.',
  url: 'https://deb.debian.org/debian/pool/main/f/fluid-soundfont/fluid-soundfont_3.1.orig.tar.gz',
  fileName: 'FluidR3_GM.sf2',
  sha256: '74594e8f4250680adf590507a306655a299935343583256f3b722c48a1bc1cb0',
  archiveEntry: 'FluidR3_GM.sf2',
);

const downloadableFonts = [fluidR3Font, fluidR3StereoFont, museScoreFont];

enum SoundfontKind { bundled, fluidR3, fluidR3Stereo, museScore, own }

/// The folder the app reads soundfonts from by itself (the `.sf2` and `.sf3` files in it), beside Downloads, Music and so on.
const defaultSoundfontFolder = '/storage/emulated/0/RemoteTunes/SF';

/// The soundfont files in [folder], by name (empty when there is no such folder).
List<String> soundfontsIn([String folder = defaultSoundfontFolder]) {
  try {
    final dir = Directory(folder);
    if (!dir.existsSync()) return const [];
    final found = [
      for (final e in dir.listSync(followLinks: false))
        if (e is File && const {'sf2', 'sf3'}.contains(e.path.split('.').last.toLowerCase())) e.path,
    ];
    found.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return found;
  } catch (_) {
    return const [];
  }
}

/// Which sounds the player uses.
class SoundfontChoice {
  const SoundfontChoice(this.kind, [this.path]);

  static const bundled = SoundfontChoice(SoundfontKind.bundled);

  final SoundfontKind kind;

  /// The file, for the downloaded one and the owner's own.
  final String? path;

  String get key => '${kind.name}|${path ?? ''}';

  String get label => switch (kind) {
        SoundfontKind.bundled => 'GeneralUser GS (comes with the app)',
        SoundfontKind.fluidR3 => 'FluidR3 GM (downloaded)',
        SoundfontKind.fluidR3Stereo => 'FluidR3 GM, full (downloaded)',
        SoundfontKind.museScore => 'MuseScore General (downloaded)',
        SoundfontKind.own => path == null ? 'Your own file' : path!.split(RegExp(r'[\\/]')).last,
      };
}

class SoundfontStore {
  SoundfontStore({Future<Directory> Function()? folder, this.download = _httpDownload, this.sha256Of}) : _folder = folder ?? _defaultFolder;

  /// The fingerprint every downloaded file must have, in place of its own (only a test sets it).
  final String? sha256Of;

  static const _choiceKey = 'karaoke_soundfont';
  static const _ownKey = 'karaoke_soundfont_own';

  final Future<Directory> Function() _folder;

  /// Fetches [url] into [to], telling how far it has got (0 to 1, or null when the size is not known).
  final Future<void> Function(String url, File to, void Function(double? done) progress) download;

  static Future<Directory> _defaultFolder() async {
    final dir = Directory('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}soundfonts');
    return dir.create(recursive: true);
  }

  DownloadableFont? _fontOf(String? name) => downloadableFonts.where((f) => f.kind.name == name).firstOrNull;

  Future<File> fontFile(DownloadableFont f) async => File('${(await _folder()).path}${Platform.pathSeparator}${f.fileName}');

  Future<bool> hasFont(DownloadableFont f) async {
    final file = await fontFile(f);
    return file.existsSync() && file.lengthSync() > 1000000;
  }

  /// What is chosen now; the bundled one when nothing was, or when the chosen file is gone.
  Future<SoundfontChoice> choice() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_choiceKey);
      final font = _fontOf(saved);
      if (font != null && await hasFont(font)) return SoundfontChoice(font.kind, (await fontFile(font)).path);
      if (saved == 'own') {
        final path = prefs.getString(_ownKey);
        if (path != null && File(path).existsSync()) return SoundfontChoice(SoundfontKind.own, path);
      }
    } catch (_) {}
    return SoundfontChoice.bundled;
  }

  Future<void> choose(SoundfontChoice c) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_choiceKey, c.kind.name);
      if (c.kind == SoundfontKind.own && c.path != null) await prefs.setString(_ownKey, c.path!);
    } catch (_) {}
  }

  /// Downloads a font (kept only when it all came and its fingerprint is right), and chooses it.
  Future<SoundfontChoice> downloadFont(DownloadableFont font, void Function(double? done) progress) async {
    final target = await fontFile(font);
    final part = File('${target.path}.part');
    final archive = File('${target.path}.archive');
    // A test passes its own fingerprint for the font it downloads.
    final expected = sha256Of ?? font.sha256;
    final inArchive = font.archiveEntry != null;
    try {
      for (final f in [part, archive]) {
        if (f.existsSync()) f.deleteSync();
      }
      // An archive is the long part; taking the font out of it is the last fifth.
      void shown(double? d) => progress(d == null ? null : (inArchive ? d * 0.8 : d));
      try {
        await download(font.url, inArchive ? archive : part, shown);
      } on TlsException {
        // HandshakeException is one of these: the secure connection was refused.
        if (!font.plainFallback) rethrow;
        await download(font.url.replaceFirst('https://', 'http://'), inArchive ? archive : part, shown);
      }
      if (inArchive) {
        if (archive.lengthSync() < 1000) throw const SoundfontException('The download did not come through.');
        try {
          await extractTarGzEntry(archive, font.archiveEntry!, part, progress: (d) => progress(0.8 + d * 0.2));
        } on TarException catch (e) {
          throw SoundfontException(e.message);
        } on FormatException {
          throw const SoundfontException('The file that came is not an archive. Try again.');
        }
        archive.deleteSync();
      }
      if (part.lengthSync() < 1000000) throw const SoundfontException('The download did not come through.');
      final fingerprint = (await sha256.bind(part.openRead()).first).toString();
      if (fingerprint != expected) throw const SoundfontException('The file that came is not the right one. Try again.');
      if (target.existsSync()) target.deleteSync();
      part.renameSync(target.path);
    } catch (e) {
      try {
        for (final f in [part, archive]) {
          if (f.existsSync()) f.deleteSync();
        }
      } catch (_) {}
      throw e is SoundfontException ? e : SoundfontException('The download failed ($e).');
    }
    final c = SoundfontChoice(font.kind, target.path);
    await choose(c);
    return c;
  }

  Future<void> deleteFont(DownloadableFont font) async {
    final f = await fontFile(font);
    if (f.existsSync()) f.deleteSync();
    if ((await SharedPreferences.getInstance()).getString(_choiceKey) == font.kind.name) await choose(SoundfontChoice.bundled);
  }

}

class SoundfontException implements Exception {
  const SoundfontException(this.message);
  final String message;
  @override
  String toString() => message;
}

Future<void> _httpDownload(String url, File to, void Function(double? done) progress) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  try {
    final request = await client.getUrl(Uri.parse(url));
    final response = await request.close();
    if (response.statusCode != 200) throw SoundfontException('The server answered ${response.statusCode}.');
    final total = response.contentLength;
    final sink = to.openWrite();
    var got = 0;
    try {
      await for (final chunk in response) {
        sink.add(chunk);
        got += chunk.length;
        progress(total > 0 ? got / total : null);
      }
    } finally {
      await sink.close();
    }
  } finally {
    client.close();
  }
}
