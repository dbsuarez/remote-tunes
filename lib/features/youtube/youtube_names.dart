/// The names of videos (title and channel), kept on the phone. The player only says the name of the one it is on, so
/// the others are asked for with YouTube's public lookup for a video's title (no key), a few at a time.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'youtube_lists.dart';
import '../tv/tv_log.dart';

class YtName {
  const YtName(this.title, this.by);

  final String title;
  final String by;
}

class YtNames {
  YtNames({http.Client? client}) : _http = client ?? http.Client();

  final http.Client _http;
  final Map<String, YtName> _known = {};
  int _turn = 0;
  bool _read = false;

  YtName? operator [](String id) => _known[id];

  /// What is kept from before. Names learned since are not replaced.
  Future<void> load() async {
    if (_read) return;
    _read = true;
    try {
      final saved = jsonDecode((await SharedPreferences.getInstance()).getString(ytTitlesKey) ?? '{}') as Map;
      for (final e in saved.entries) {
        final v = e.value as List;
        _known.putIfAbsent('${e.key}', () => YtName('${v[0]}', '${v[1]}'));
      }
    } catch (_) {}
  }

  /// The player told the name of what it is on.
  void note(String id, String title, String by) {
    if (title.isNotEmpty) _known[id] = YtName(title, by);
  }

  Future<void> save() async {
    final all = _known.entries.toList();
    final keep = all.skip(all.length > 1500 ? all.length - 1500 : 0);
    await (await SharedPreferences.getInstance())
        .setString(ytTitlesKey, jsonEncode({for (final e in keep) e.key: [e.value.title, e.value.by]}));
  }

  /// Looks up those without a name, four at a time. [progress] is called now and then, and a newer call stops an older one.
  Future<void> lookUp(List<String> ids, {void Function()? progress}) async {
    final turn = ++_turn;
    await load();
    final missing = [for (final id in ids) if (!_known.containsKey(id)) id];
    for (var i = 0; i < missing.length; i += 4) {
      if (turn != _turn) return;
      await Future.wait(missing.skip(i).take(4).map(_one));
      if (i % 16 == 0 || i + 4 >= missing.length) progress?.call();
    }
    if (missing.isNotEmpty && turn == _turn) await save();
  }

  Future<void> _one(String id) async {
    try {
      final r = await _http
          .get(Uri.https('www.youtube.com', '/oembed', {'url': 'https://www.youtube.com/watch?v=$id', 'format': 'json'}))
          .timeout(const Duration(seconds: 10));
      if (r.statusCode != 200) return;
      final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map;
      _known[id] = YtName('${j['title'] ?? ''}', '${j['author_name'] ?? ''}');
    } catch (e) {
      logProblem('YouTube: reading a name', e);
      // It keeps its number until another time.
    }
  }

  /// What the lists show for a video.
  String titleOf(String id, int number) => _known[id]?.title ?? 'Video $number';
}
