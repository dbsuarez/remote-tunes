/// The sounds for the karaoke player (soundfonts): the one that comes with the app, a larger one that is downloaded
/// when the owner asks, or one of their own files. What was chosen is remembered.
library;

import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The soundfont inside the app (GeneralUser GS, free to use in programs; see its licence file beside it).
const bundledSoundfontAsset = 'assets/soundfonts/GeneralUser-GS.sf2';

/// The larger one: MuseScore General (MIT licence), the compressed `.sf3` of about 40 MB.
const museScoreUrl = 'https://ftp.osuosl.org/pub/musescore/soundfont/MuseScore_General/MuseScore_General.sf3';
const museScoreFileName = 'MuseScore_General.sf3';

/// The file never changes (it is from 2020), so its fingerprint is known. A phone that cannot make the secure connection
/// to that server (its list of trusted certificates is too old) fetches it by the plain address, and the fingerprint
/// shows it is the right file.
const museScoreSha256 = '5b85b6c2c61d10b2b91cddd41efcce7b25cd31c8271d511c73afafbef20b6fa3';

enum SoundfontKind { bundled, museScore, own }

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
        SoundfontKind.museScore => 'MuseScore General (downloaded)',
        SoundfontKind.own => path == null ? 'Your own file' : path!.split(RegExp(r'[\\/]')).last,
      };
}

class SoundfontStore {
  SoundfontStore({Future<Directory> Function()? folder, this.download = _httpDownload, this.sha256Of = museScoreSha256})
      : _folder = folder ?? _defaultFolder;

  /// The fingerprint the downloaded file must have (a test passes its own).
  final String sha256Of;

  static const _choiceKey = 'karaoke_soundfont';
  static const _ownKey = 'karaoke_soundfont_own';

  final Future<Directory> Function() _folder;

  /// Fetches [url] into [to], telling how far it has got (0 to 1, or null when the size is not known).
  final Future<void> Function(String url, File to, void Function(double? done) progress) download;

  static Future<Directory> _defaultFolder() async {
    final dir = Directory('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}soundfonts');
    return dir.create(recursive: true);
  }

  Future<File> museScoreFile() async => File('${(await _folder()).path}${Platform.pathSeparator}$museScoreFileName');

  Future<bool> hasMuseScore() async {
    final f = await museScoreFile();
    return f.existsSync() && f.lengthSync() > 1000000;
  }

  /// What is chosen now; the bundled one when nothing was, or when the chosen file is gone.
  Future<SoundfontChoice> choice() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      switch (prefs.getString(_choiceKey)) {
        case 'museScore' when await hasMuseScore():
          return SoundfontChoice(SoundfontKind.museScore, (await museScoreFile()).path);
        case 'own':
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

  /// Downloads MuseScore General (kept only when it all came), and chooses it.
  Future<SoundfontChoice> downloadMuseScore(void Function(double? done) progress) async {
    final target = await museScoreFile();
    final part = File('${target.path}.part');
    try {
      if (part.existsSync()) part.deleteSync();
      try {
        await download(museScoreUrl, part, progress);
      } on HandshakeException {
        // The secure connection was refused: the plain address, checked by the fingerprint below.
        await download(museScoreUrl.replaceFirst('https://', 'http://'), part, progress);
      } on TlsException {
        await download(museScoreUrl.replaceFirst('https://', 'http://'), part, progress);
      }
      if (part.lengthSync() < 1000000) throw const SoundfontException('The download did not come through.');
      final fingerprint = (await sha256.bind(part.openRead()).first).toString();
      if (fingerprint != sha256Of) throw const SoundfontException('The file that came is not the right one. Try again.');
      if (target.existsSync()) target.deleteSync();
      part.renameSync(target.path);
    } catch (e) {
      try {
        if (part.existsSync()) part.deleteSync();
      } catch (_) {}
      throw e is SoundfontException ? e : SoundfontException('The download failed ($e).');
    }
    final c = SoundfontChoice(SoundfontKind.museScore, target.path);
    await choose(c);
    return c;
  }

  Future<void> deleteMuseScore() async {
    final f = await museScoreFile();
    if (f.existsSync()) f.deleteSync();
    if ((await SharedPreferences.getInstance()).getString(_choiceKey) == 'museScore') await choose(SoundfontChoice.bundled);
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
