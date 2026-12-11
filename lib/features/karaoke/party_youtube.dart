/// YouTube songs in a party: what guests and the host find (by the owner's key, or a link they paste), and the list of those
/// that were sung, kept with the other Tube-oke lists to choose from at the next party.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../tv/tv_log.dart';
import '../youtube/youtube_lists.dart';
import '../youtube/youtube_names.dart';
import '../youtube/youtube_search.dart';
import 'party_server.dart';

/// The Tube-oke list the party's songs go into.
const ytPartyList = 'Party songs';

/// A YouTube song in the queue is 'yt:' and the id of its video.
String ytPathOf(String id) => 'yt:$id';
String? ytIdOf(String path) => path.startsWith('yt:') ? path.substring(3) : null;

class PartyYoutube {
  PartyYoutube({http.Client? client, Future<String?> Function()? bundled})
      : _http = client ?? http.Client(),
        _bundled = bundled ?? bundledYtLists,
        _names = YtNames(client: client);

  final http.Client _http;
  final Future<String?> Function() _bundled;
  final YtNames _names;

  /// What was found in this party, by the id of the video (the names kept are only those that were asked for).
  final _seen = <String, PartySong>{};
  List<String> _saved = const [];

  /// The owner's key (set again when it is changed in the settings).
  static String key = '';
  final _searches = <String, (DateTime, List<PartySong>)>{};

  static const _searchesKey = 'rt.youtube.searches';

  /// YouTube lets what it answered be kept this long.
  static const _searchKept = Duration(days: 30);

  /// Whether YouTube can be searched (with a key).
  bool get canSearch => key.isNotEmpty;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      key = prefs.getString(ytKeyKey) ?? '';
      final lists = await loadYtLists(prefs, bundled: _bundled);
      _saved = [for (final l in lists) if (l.name == ytPartyList) ...l.videos];
      if (_searches.isEmpty) _readSearches(prefs.getString(_searchesKey));
      await _names.load();
      // One whose name was lost gets it again.
      unawaited(_names.lookUp(_saved).catchError((_) {}));
    } catch (e) {
      logProblem('party: reading the YouTube songs', e);
    }
  }

  void _readSearches(String? text) {
    try {
      for (final e in (jsonDecode(text ?? '{}') as Map).entries) {
        final v = e.value as List;
        final at = DateTime.fromMillisecondsSinceEpoch(v[0] as int);
        if (DateTime.now().difference(at) > _searchKept) continue;
        _searches['${e.key}'] = (at, [for (final s in v[1] as List) _song('${s[0]}', '${s[1]}', '${s[2]}')]);
      }
    } catch (_) {}
  }

  Future<void> _keepSearches() async {
    while (_searches.length > 100) {
      _searches.remove(_searches.keys.first);
    }
    await (await SharedPreferences.getInstance()).setString(
      _searchesKey,
      jsonEncode({for (final e in _searches.entries) e.key: [e.value.$1.millisecondsSinceEpoch, [for (final s in e.value.$2) [ytIdOf(s.path), s.title, s.artist]]]}),
    );
  }

  static PartySong _song(String id, String title, String by) => PartySong(number: 0, title: title, artist: by, path: ytPathOf(id));

  /// The song of a video that was found or is saved (null: neither).
  PartySong? known(String id) {
    final seen = _seen[id];
    if (seen != null) return seen;
    final name = _names[id];
    if (name != null) return _song(id, name.title, name.by);
    return _saved.contains(id) ? _song(id, 'YouTube video', '') : null;
  }

  /// The songs of earlier parties with all the [words] in their name, the newest first.
  List<PartySong> saved([String words = '']) {
    final w = words.toLowerCase().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
    return [
      for (final id in _saved.reversed)
        if (known(id) case final s? when w.every('${s.title} ${s.artist}'.toLowerCase().contains)) s,
    ];
  }

  /// Asks YouTube for karaoke videos. The same words asked again do not use up another search of the day.
  Future<List<PartySong>> find(String words) async {
    final clean = words.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    if (clean.isEmpty) return const [];
    final asked = clean.contains('karaoke') ? clean : '$clean karaoke';
    final before = _searches[asked];
    if (before != null && DateTime.now().difference(before.$1) < _searchKept) {
      _note(before.$2);
      return before.$2;
    }
    if (!canSearch) throw const YtProblem('Searching YouTube needs a key (party settings, Queue). A pasted link works without one.');
    final found = [
      for (final r in await YouTubeSearch(key, client: _http).find(asked, playlists: false))
        if (r.videoId case final id?) _song(id, r.title, r.channel),
    ];
    _note(found);
    _searches[asked] = (DateTime.now(), found);
    unawaited(_keepSearches().catchError((_) {}));
    return found;
  }

  void _note(List<PartySong> songs) {
    for (final s in songs) {
      _seen[ytIdOf(s.path)!] = s;
    }
  }

  static final _link = RegExp(r'(?:youtu\.be/|youtube\.com/(?:watch\?(?:\S*&)?v=|shorts/|embed/|live/))([\w-]{11})');

  /// The video a pasted text is a link to (null: it is none).
  static String? videoIn(String text) => _link.firstMatch(text)?.group(1);

  /// The song of a pasted link.
  Future<PartySong> fromLink(String text) async {
    final id = videoIn(text);
    if (id == null) throw const YtProblem('That is not a link to a YouTube video.');
    final had = known(id);
    if (had != null && had.title != 'YouTube video') return had;
    final http.Response r;
    try {
      r = await _http.get(Uri.https('www.youtube.com', '/oembed', {'url': 'https://www.youtube.com/watch?v=$id', 'format': 'json'})).timeout(const Duration(seconds: 10));
    } catch (_) {
      throw const YtProblem('YouTube could not be reached. Check the internet connection.');
    }
    if (r.statusCode == 401 || r.statusCode == 403) throw const YtProblem('The owner of that video does not let other apps play it. Try another one.');
    if (r.statusCode != 200) throw const YtProblem('That video could not be found.');
    final Map<dynamic, dynamic> j;
    try {
      j = jsonDecode(utf8.decode(r.bodyBytes)) as Map;
    } catch (_) {
      throw const YtProblem('That video could not be found.');
    }
    final song = _song(id, '${j['title'] ?? 'YouTube video'}', '${j['author_name'] ?? ''}');
    _note([song]);
    return song;
  }

  /// Puts the song in the list of party songs (once, however often it is sung).
  Future<void> keep(String id) async {
    final song = known(id);
    if (song != null) {
      _names.note(id, song.title, song.artist);
      await _names.save();
    }
    await _change((lists) => withYtVideo(lists, ytPartyList, id));
  }

  /// Makes a list of videos, with the names a guest's page has for them.
  Future<void> addList(String name, List<({String id, String title, String artist})> videos) async {
    for (final v in videos) {
      if (known(v.id) == null) _names.note(v.id, v.title, v.artist);
    }
    await _names.save();
    await _change((lists) => videos.fold(lists, (l, v) => withYtVideo(l, name, v.id)));
  }

  /// Takes one out that can not be played.
  Future<void> drop(String id) => _change((lists) {
        final at = lists.where((l) => l.name == ytPartyList).firstOrNull?.videos.indexOf(id) ?? -1;
        return at < 0 ? lists : withoutYtVideo(lists, ytPartyList, at);
      });

  Future<void> _changing = Future.value();

  // One after the other: each works from what the one before left.
  Future<void> _change(List<YtList> Function(List<YtList>) how) => _changing = _changing.then((_) async {
        try {
          final prefs = await SharedPreferences.getInstance();
          final lists = how(await loadYtLists(prefs, bundled: _bundled));
          await saveYtLists(prefs, lists);
          _saved = [for (final l in lists) if (l.name == ytPartyList) ...l.videos];
        } catch (e) {
          logProblem('party: keeping a YouTube song', e);
        }
      });
}
