/// The karaoke party: the phone serves a page that guests open from a QR code (same Wi-Fi, no app needed). They give a name,
/// search the songs and reserve them; the songs go into the same list the keypad fills, with the guest's name on them.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

import 'package:qr_flutter/qr_flutter.dart' show QrCode, QrErrorCorrectLevel, QrImage;

import '../../core/keep_alive.dart';
import '../../core/network_addresses.dart';
import 'direct_connect.dart' show DirectConnect;
import 'duet.dart' show DuetTurns;
import 'karaoke_playlist_file.dart';
import 'karaoke_playlists.dart';
import 'karaoke_intake.dart' show customNumberOf;
import 'karaoke_library.dart' show songNameOf;
import 'karaoke_reservations.dart';
import 'party_host_page.dart';
import 'party_mp3s.dart' show PartyMp3Play, isPartyMp3, partyMp3NameOf;
import 'party_page.dart';
import 'party_photos.dart' show PartyPhotoBook;
import 'party_songbook.dart';
import 'melody_memory.dart' show nextMelodyLevel;
import 'party_rules.dart';
import 'party_saved.dart';
import 'party_shared.dart';
import 'party_suggest.dart' show IdleKind, IdlePage;
import 'party_youtube.dart';
import '../youtube/youtube_search.dart' show YtProblem;
import 'machine_numbers.dart';

/// A song a guest can ask for.
class PartySong {
  const PartySong({required this.number, required this.title, required this.artist, required this.path});

  final int number;
  final String title;
  final String artist;

  /// What the player is given to play it.
  final String path;
}

/// What the host's page can do to the stage (the stage fills it in while it is open).
class PartyHostControl {
  const PartyHostControl({
    required this.togglePlay,
    required this.stop,
    required this.playing,
    this.volume,
    this.setVolume,
    this.key,
    this.changeKey,
    this.tempo,
    this.changeTempo,
    this.background,
    this.setBackground,
    this.nextVideo,
    this.melody,
    this.setMelody,
  });

  /// How loud the guide melody of the song being sung is, 0 to 100 % (null: no song with a melody found).
  final int? Function()? melody;

  /// How loud the guide melody of the song being sung is to be (0 to 100 %).
  final Future<void> Function(int level)? setMelody;

  /// The speed of the song being sung, in percent from its own (null: no song whose speed can change).
  final int? Function()? tempo;
  final Future<void> Function(int delta)? changeTempo;

  /// What is behind the words ('video', 'colors', 'camera' or 'other'), the video shown (its file name), and the videos there are.
  final ({String kind, String? video, List<String> videos}) Function()? background;

  /// Puts [kind] behind the words ('video' with the file name [video], 'colors' or 'camera'). Null when done, else what was wrong.
  final String? Function(String kind, String? video)? setBackground;

  /// Another video of the rotation now. Null when done, else what was wrong.
  final String? Function()? nextVideo;

  /// The songs' volume, 0 to 1 (null: not known here).
  final double Function()? volume;
  final Future<void> Function(double volume)? setVolume;

  /// The key of the song being sung, in half steps from its own (null: no song whose key can change).
  final int? Function()? key;

  /// Moves the song being sung up or down by [delta] half steps.
  final Future<void> Function(int delta)? changeKey;

  /// Pause or play the song being sung.
  final Future<void> Function() togglePlay;

  /// End the song being sung (no score) and go on to the next one.
  final Future<void> Function() stop;
  final bool Function() playing;
}

class PartyServer {
  PartyServer({
    required this.reservations,
    required this.search,
    required this.byNumber,
    this.songbook,
    this.allSongs,
    this.onReport,
    this.keepAlive = const NoKeepAlive(),
    required this.nowPlaying,
    this.perGuest = 3,
    this.rules,
    this.maxGuests = 100,
    this.addressesOf = localIpv4Addresses,
    bool Function()? directOn,
    this.remember = false,
    Random? random,
    DateTime Function()? clock,
  })  : _directOn = directOn ?? (() => DirectConnect.instance.network != null),
        _random = random ?? Random.secure(),
        _now = clock ?? DateTime.now;

  final DateTime Function() _now;

  final KaraokeReservations reservations;

  /// The songs matching the words typed (at most [limit]).
  final List<PartySong> Function(String words, int limit) search;
  final PartySong? Function(int number) byNumber;

  /// A guest says the song being sung is wrong (by, song, reason).
  final void Function(String by, PartySong song, String reason)? onReport;

  /// The songs to leaf through (null: the guest page has no songbook).
  final PartySongbook? songbook;

  /// All the songs, to find those a guest saved at another host (null: they are found by their number only).
  final List<PartySong> Function()? allSongs;

  /// The lists guests saved.
  late final PartySaved saved = PartySaved(byNumber: byNumber, songs: allSongs, onDisk: remember);

  /// Keeps the app running with the phone locked, for as long as guests can come.
  final KeepAlive keepAlive;

  /// The lists guests share, and those they gave to the host.
  late final PartyShared shared = PartyShared(onDisk: remember);

  /// Makes a playlist of a list a guest gave, and gives what to say about it (null: guests can not give any).
  Future<String> Function(SharedList list)? takeList;

  /// The TV's own sound settings on the host's page (the TV's own party only): [state] what is shown ({values, items, ...}),
  /// [set] a change ('snd.' + its name), or "try", "stop", "suggested", "before". Null when it is done, else why not.
  ({Map<String, Object?> Function() state, Future<String?> Function(String name, Object? value) set})? tvSound;

  /// The TV's own party (its host's page says so: some settings are only for it).
  bool tvAlone = false;

  /// The party's MP3s (null, or none: the guest page has no MP3s tab).
  PartyMp3Play? mp3;

  /// Takes a list a guest gave by putting its songs in the queue, sung by that guest (the TV's own party: no playlists there).
  Future<String> queueList(SharedList list) async {
    var added = 0;
    for (final s in list.songs) {
      if (s['number'] case final int n) {
        if (byNumber(n) case final song? when reservations.reserve(song.path, by: list.by) > 0) added++;
      }
    }
    await shared.removeGift(list.id);
    if (added == 0) return 'Those songs are waiting already, or are not here any more.';
    rules?.addSinger(list.by);
    return '$added song${added == 1 ? '' : 's'} of "${list.name}" (${list.by}) in the queue.';
  }

  /// The song being sung now (null: none).
  final String? Function() nowPlaying;

  /// Plays a guest's sound ('cheer', 'applause' or 'boo') while a song is sung (null: guests have no sounds here).
  Future<void> Function(String sound)? onSound;

  /// A digit a guest pressed on their keypad: the stage says it as it says its own (its rules decide when; null: no stage).
  void Function(String digit)? onDigit;

  /// What a guest has typed on their keypad now (empty: nothing, or it was reserved), for the screen to show with their name.
  void Function(String who, String typed)? onTyped;

  /// How far apart one guest's sounds are, and anyone's (so they do not pile up).
  static const soundGap = Duration(seconds: 5);
  static const anySoundGap = Duration(milliseconds: 800);
  static const sounds = {'cheer', 'applause', 'boo'};
  final Map<String, DateTime> _lastSound = {};
  DateTime? _lastAnySound;

  /// The photo collages guests can see and download.
  final PartyPhotoBook photos = PartyPhotoBook();

  /// The guest called to get ready (their song is next and this one is ending): their page says so. Null: nobody.
  String? readyCall;

  /// How many songs a guest can have waiting at once (0: no limit). Ignored when [rules] is given: they have their own.
  final int perGuest;

  /// The party's rules (queue mode, limits, scoring). Without them the guests are held only to [perGuest].
  final PartyRules? rules;
  final Future<List<String>> Function() addressesOf;

  /// Whether Direct Connect (the phone's own Wi-Fi network) is on.
  final bool Function() _directOn;

  /// Android gives the phone this address on a Wi-Fi network it makes itself (Wi-Fi Direct).
  static const directPrefix = '192.168.49.';

  /// The addresses guests can use: the phone's own network only while Direct Connect is on (Android can leave it up after).
  Future<List<String>> _addresses() async => [for (final a in await addressesOf()) if (_directOn() || !a.startsWith(directPrefix)) a];
  final Random _random;

  /// How many can join, and how much a request may carry: more than a party needs.
  final int maxGuests;
  static const _maxBody = 8 * 1024;

  /// ... and one with a list of saved songs.
  static const _maxList = 96 * 1024;

  HttpServer? _http;

  /// The YouTube songs: set by the party stage while it is open (null: guests are not offered any).
  PartyYoutube? youtube;

  /// The host's saved playlists, for the host's page to drop one into the queue (set by the stage; null: none offered).
  KaraokePlaylists? playlists;

  /// Set by the party stage while it is open: what the guests' overview shows (most sung, top scores and so on), as the
  /// stage's own pages between songs have it. Without it the overview has none of them.
  List<({IdleKind kind, IdlePage page})> Function()? overview;

  /// Set by the party stage while it is open: lets the host's page pause and skip.
  PartyHostControl? hostControl;

  /// The secret of the host's page (not the room code: guests know that). The page gets it with the host passkey.
  late String hostKey = List.generate(12, (_) => 'abcdefghijkmnpqrstuvwxyz23456789'[_random.nextInt(32)]).join();

  /// The host's passkey: typed on the host's page opened at the plain address ([hostHomes]), it opens that page whatever party runs,
  /// so a phone kept on it never needs the new link. Six digits; [defaultPasskey] until the host changes it. Kept on this device
  /// only (not under karaoke_ or party_: it stays out of the backup, as the codes do).
  static const passkeyKey = 'host_passkey', defaultPasskey = '000000';
  String _passkey = defaultPasskey;
  bool _passkeyRead = false;

  Future<String> passkey() async {
    if (!_passkeyRead) {
      try {
        final kept = (await SharedPreferences.getInstance()).getString(passkeyKey);
        if (kept != null && isPasskey(kept)) _passkey = kept;
        _passkeyRead = true;
      } catch (_) {/* the default for now */}
    }
    return _passkey;
  }

  Future<void> setPasskey(String pass) async {
    if (!isPasskey(pass)) throw ArgumentError.value(pass, 'pass', 'six digits');
    _passkey = pass;
    _passkeyRead = true;
    await (await SharedPreferences.getInstance()).setString(passkeyKey, pass);
  }

  static bool isPasskey(Object? pass) => pass is String && RegExp(r'^\d{6}$').hasMatch(pass);

  /// Wrong passkeys in a row, and until when no more are tried (a guest trying them all, one after another).
  int _wrongPasses = 0;
  DateTime? _passWait;
  static const passTries = 5, passWait = Duration(seconds: 60);

  /// The addresses of the host's page (the link the host opens on a second phone): plain, the same for every party on this device.
  /// No key in them: the host passkey opens the page, so a QR code seen by a guest is no way in.
  Future<List<String>> hostUrls() async => [for (final a in await _addresses()) 'http://$a:$port/host'];
  final Map<String, String> _guests = {};

  /// When each guest's page last asked how the party is (it asks every few seconds while it is open).
  final Map<String, DateTime> _seen = {};

  /// How many guests joined.
  final ValueNotifier<int> guestCount = ValueNotifier(0);

  /// The code in the address: a request without it is turned away.
  late String room = _makeRoom();

  String _makeRoom() {
    const letters = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
    return '${List.generate(3, (_) => letters[_random.nextInt(letters.length)]).join()}-${1000 + _random.nextInt(9000)}';
  }

  /// Keeps the code and the guests when the app closes and opens again, so that nobody has to scan again. Ended with [stop], or after
  /// [rememberFor].
  final bool remember;
  static const rememberFor = Duration(hours: 12);
  // Not under karaoke_ or party_: those go in the backup, and codes must not.
  static const _prefsKey = 'guests_session';
  bool _looked = false;

  /// The port of the party taken up again: the guests' pages are still looking there.
  int? _port;

  /// Takes the party that was going on before the app closed. False: there is none.
  Future<bool> _recall() async {
    if (!remember || _looked) return false;
    _looked = true;
    await shared.load();
    final taken = await _recallParty();
    if (!taken) await shared.endParty();
    return taken;
  }

  Future<bool> _recallParty() async {
    try {
      final text = (await SharedPreferences.getInstance()).getString(_prefsKey);
      if (text == null) return false;
      final m = jsonDecode(text) as Map<String, dynamic>;
      final age = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(m['at'] as int));
      if (age.isNegative || age > rememberFor) return false;
      final names = (m['guests'] as Map<String, dynamic>).cast<String, String>();
      room = m['room'] as String;
      hostKey = m['key'] as String;
      _port = m['port'] as int?;
      _guests.addAll(names);
      guestCount.value = _guests.length;
      names.values.forEach(rules?.addSinger ?? (_) {});
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _keep() async {
    if (!remember) return;
    try {
      final text = jsonEncode({'room': room, 'key': hostKey, 'port': port, 'guests': _guests, 'at': DateTime.now().millisecondsSinceEpoch});
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('karaoke_party_session'); // where 1.0.102 kept it
      await prefs.setString(_prefsKey, text);
    } catch (_) {/* the party goes on; only a restart makes a new code */}
  }

  Future<void> _forget() async {
    if (!remember) return;
    try {
      await (await SharedPreferences.getInstance()).remove(_prefsKey);
    } catch (_) {/* it runs out by itself */}
  }

  /// Opens again for the guests of a party that was not ended (when the app was closed or updated in between).
  Future<void> resume({int wanted = 8080}) async {
    if (_http == null && await _recall()) await start(wanted: wanted);
  }

  bool get running => _http != null;
  int get port => _http?.port ?? 0;

  /// Starts serving (on [wanted] or the next free port; 0 takes any).
  Future<void> start({int wanted = 8080}) => _starting ??= _start(wanted).whenComplete(() => _starting = null);

  Future<void>? _starting;

  Future<void> _start(int wanted) async {
    if (_http != null) return;
    await _recall();
    final handler = const Pipeline().addMiddleware(_cors()).addHandler(_handle);
    HttpServer? server;
    // The usual port first, so the address is the one guests know (and the printed codes show); the next free one when it is taken.
    for (var p = wanted; p < wanted + 10 && server == null; p++) {
      try {
        server = await shelf_io.serve(handler, InternetAddress.anyIPv4, wanted == 0 ? 0 : p);
      } on SocketException {
        if (wanted == 0) rethrow;
      }
    }
    server ??= await shelf_io.serve(handler, InternetAddress.anyIPv4, 0);
    _http = server;
    // A party taken up again that was on another port: the pages its guests have open are still looking there, so it stays open
    // too, until the party ends.
    final before = _port;
    if (before != null && before > 0 && before != server.port) {
      try {
        _before = await shelf_io.serve(handler, InternetAddress.anyIPv4, before);
      } on SocketException {/* taken: those pages are scanned again */}
    }
    unawaited(keepAlive.hold('party', 'Karaoke party'));
    await _keep();
  }

  /// The port of a party taken up again, kept open beside the usual one (see [_start]).
  HttpServer? _before;

  Future<void> stop() async {
    final s = _http;
    _http = null;
    unawaited(_before?.close(force: true));
    _before = null;
    if (s != null) unawaited(keepAlive.release('party'));
    await s?.close(force: true);
    _guests.clear();
    guestCount.value = 0;
    _looked = true;
    await shared.endParty();
    await _forget();
  }

  void dispose() {
    final s = _http;
    _http = null;
    unawaited(_before?.close(force: true));
    _before = null;
    if (s != null) {
      unawaited(keepAlive.release('party'));
      unawaited(s.close(force: true));
    }
    _guests.clear();
    shared.dispose();
    guestCount.dispose();
  }

  /// Whether the guests' address carries the party code. Without the rules (a bare party) it does.
  bool get askCode => rules?.askCode ?? true;

  /// What follows the address of the phone in a guest's link.
  String get joinPath => askCode ? '/?r=$room' : '/';

  /// The addresses a guest can open (one for each network the phone is on).
  Future<List<String>> urls() async => [for (final a in await _addresses()) 'http://$a:$port$joinPath'];

  Middleware _cors() => (inner) => (request) async {
        final response = await inner(request);
        return response.change(headers: {'Cache-Control': 'no-store'});
      };

  Response _json(Object body, [int status = 200]) => Response(status, body: jsonEncode(body), headers: {'Content-Type': 'application/json; charset=utf-8'});

  /// The guests' page, under the party's name.
  String _page() {
    final name = const HtmlEscape().convert(rules?.partyName ?? PartyRules.partyDefault);
    return partyPage.replaceFirst('<title>Karaoke<', '<title>$name<').replaceFirst('id="party">Karaoke<', 'id="party">$name<');
  }

  Future<Response> _handle(Request request) async {
    final path = request.url.path;
    if (path == 'host') {
      // Without this party's key the page asks for the host passkey (its APIs say no until then).
      return Response.ok(partyHostPage, headers: {'Content-Type': 'text/html; charset=utf-8'});
    }
    if (path.isEmpty) return Response.ok(_page(), headers: {'Content-Type': 'text/html; charset=utf-8'});
    if (!path.startsWith('api/')) return Response.notFound('Not found');
    final api = path.substring(4);
    // (The host's page at the plain address does not know this party's code yet: the passkey gets it.)
    if (askCode && api != 'hlogin' && request.url.queryParameters['r'] != room) return _json({'error': 'The party has a new code. Scan the QR code again.', 'gone': true}, 403);
    Map<String, dynamic> body = const {};
    if (request.method == 'POST') {
      try {
        final bytes = <int>[];
        await for (final part in request.read()) {
          bytes.addAll(part);
          if (bytes.length > (api.startsWith('saved') || api == 'sharelist' ? _maxList : _maxBody)) return _json({'error': 'That is too much.'}, 413);
        }
        final decoded = jsonDecode(utf8.decode(bytes));
        if (decoded is Map<String, dynamic>) body = decoded;
      } catch (_) {
        return _json({'error': 'That did not make sense.'}, 400);
      }
    }
    if (api.startsWith('h') && api != 'join' && _hostApis.contains(api)) {
      if (request.url.queryParameters['k'] != hostKey) return _json({'error': 'That is not the host.'}, 403);
      if (api == 'hlistfile') return _listFile(request.url.queryParameters['id']);
      return _hostApi(api, body);
    }
    switch (api) {
      case 'hlogin':
        return _hostLogin(body);
      case 'join':
        return _join(body);
      case 'songs':
        return _songs(request.url.queryParameters['q'] ?? '');
      case 'mp3s':
        mp3?.refreshTv();
        final words = (request.url.queryParameters['q'] ?? '').trim();
        final all = mp3?.list();
        final found = all == null ? const <PartySong>[] : (words.isEmpty ? all.first(1 << 30) : all.search(words, 1 << 30));
        // A page of 50 by title; a page past the end is the last one.
        const perPage = 50;
        final pages = found.isEmpty ? 1 : (found.length + perPage - 1) ~/ perPage;
        final page = (int.tryParse(request.url.queryParameters['page'] ?? '') ?? 1).clamp(1, pages);
        final shown = found.skip((page - 1) * perPage).take(perPage);
        return _json({
          'total': all?.songs.length ?? 0,
          'found': found.length,
          'page': page,
          'pages': pages,
          'songs': [for (final s in shown) {'mp3': s.path, 'title': s.title, 'artist': s.artist, 'src': mp3!.sourceOf(s.path).name}],
        });
      case 'yt':
        return _ytSaved(request.url.queryParameters['q'] ?? '');
      case 'ytfind':
        return _ytFind(body, (yt) => yt.find('${body['q'] ?? ''}'));
      case 'ytlink':
        return _ytFind(body, (yt) async => [await yt.fromLink('${body['url'] ?? ''}')]);
      case 'browse':
        return _browse(request.url.queryParameters);
      case 'state':
        return _state(request.url.queryParameters['token'] ?? '');
      case 'overview':
        return _overview(request.url.queryParameters['token'] ?? '', request.requestedUri);
      case 'savedlists':
        return _savedLists(body);
      case 'rename':
        return _rename(body);
      case 'reserve':
        return _reserve(body);
      case 'remove':
        return _remove(body);
      case 'duet':
        return _duet(body);
      case 'move':
        return _move(body);
      case 'sharelist':
        return _shareList(body);
      case 'unshare':
        return _unshare(body);
      case 'shared':
        return _sharedLists(request.url.queryParameters);
      case 'savedmatch':
        return _savedMatch(body);
      case 'savedkeep':
        return _savedKeep(body);
      case 'savedfind':
        return _savedFind(body);
      case 'stop':
        return _stopOwn(body);
      case 'melody':
        return _melodyOwn(body);
      case 'tune':
        return _tuneOwn(body);
      case 'report':
        return _report(body);
      case 'sound':
        return _sound(body);
      case 'digit':
        return _digit(body);
      case 'photos':
        return _photoList(request.url.queryParameters['token'] ?? '');
      case 'photo':
        return _photo(request.url.queryParameters);
      case 'vote':
        final from = request.context['shelf.io.connection_info'];
        return _vote(body, from is HttpConnectionInfo ? from.remoteAddress.address : null);
    }
    return Response.notFound('Not found');
  }

  static const _hostApis = {'hstate', 'hplay', 'hstop', 'hnext', 'hup', 'hremove', 'hduet', 'hclear', 'hgift', 'hadd', 'haddlist', 'hsavequeue', 'hlistfile', 'hset', 'hlist', 'hlistrename', 'hlistdelete', 'hlistcopy', 'hlistremove', 'hlistmove', 'hlistadd'};

  /// The songs a singer may have waiting, as the settings offer them (-1: no limit).
  static const limits = [-1, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10];

  /// The host's page: what is going on, and the buttons that run the party.
  Future<Response> _hostApi(String api, Map<String, dynamic> body) async {
    final items = reservations.items;
    String? said;
    String? savedId;
    Map<String, Object?>? opened;
    int? index() {
      final i = body['index'];
      return i is int && i >= 0 && i < items.length ? i : null;
    }

    switch (api) {
      case 'hplay':
        await hostControl?.togglePlay();
      case 'hstop':
        await hostControl?.stop();
      case 'hnext':
        final i = index();
        if (i == null) return _json({'error': 'That song is gone.'}, 404);
        reservations.reserveFirst(items[i], by: reservations.singerOf(items[i]));
      case 'hup':
        final i = index();
        if (i == null) return _json({'error': 'That song is gone.'}, 404);
        if (reservations.fair) return _json({'error': 'The fair queue decides the order. Use Play next.'}, 409);
        reservations.moveUp(i);
      case 'hremove':
        final i = index();
        if (i == null) return _json({'error': 'That song is gone.'}, 404);
        reservations.removeAt(i);
      case 'hduet':
        final i = index();
        if (i == null) return _json({'error': 'That song is gone.'}, 404);
        final partner = body['with'] is String ? (body['with'] as String).trim() : '';
        if (partner.length > 40) return _json({'error': 'That name is too long.'}, 400);
        reservations.setPartner(items[i], partner);
      case 'hclear':
        reservations.clear();
      // A list a guest gave the host: taken (a playlist on the phone, the queue on the TV) or not.
      case 'hgift':
        final gift = shared.gifts.where((l) => l.id == body['id']).firstOrNull;
        if (gift == null) return _json({'error': 'That list is gone.'}, 404);
        if (body['take'] == true && takeList != null) {
          said = await takeList!(gift);
        } else {
          await shared.removeGift(gift.id);
        }
      case 'hadd':
        final number = body['number'];
        final song = number is int ? byNumber(number) : null;
        if (song == null) return _json({'error': 'That song is not in the list.'}, 404);
        final host = rules?.hostName;
        if (reservations.reserve(song.path, by: host) == 0) return _json({'error': 'That song is waiting already.'}, 409);
        if (host != null) rules?.addSinger(host);
      case 'haddlist':
        final list = playlists?.lists.where((l) => l.id == body['id']).firstOrNull;
        if (list == null) return _json({'error': 'That playlist is gone.'}, 404);
        final host = rules?.hostName;
        var added = 0;
        // As in the list, shuffled, or A to Z by title (the host page asks which).
        final order = AddOrder.values.where((o) => o.name == body['order']).firstOrNull ?? AddOrder.listed;
        final paths = inAddOrder([for (final p in list.songs) if (_songOf(p) != null) p], order, (p) => _songOf(p)?.title ?? p, _random);
        for (final path in paths) {
          if (reservations.reserve(path, by: host) > 0) added++;
        }
        if (added == 0) return _json({'error': 'Those songs are waiting already.'}, 409);
        if (host != null) rules?.addSinger(host);
        said = '$added song${added == 1 ? '' : 's'} of "${list.name}" added to the queue.';
      // A playlist opened to change it: its songs come back as 'open'.
      case 'hlist' || 'hlistrename' || 'hlistdelete' || 'hlistcopy' || 'hlistremove' || 'hlistmove' || 'hlistadd':
        final lists = playlists;
        if (lists == null) return _json({'error': 'Playlists are on the main phone only.'}, 409);
        if (!lists.loaded) await lists.load();
        final list = lists.byId('${body['id'] ?? ''}');
        if (list == null) return _json({'error': 'That playlist is gone.'}, 404);
        final name = '${body['name'] ?? ''}'.trim();
        int? at(Object? i) => i is int && i >= 0 && i < list.songs.length ? i : null;
        switch (api) {
          case 'hlistrename':
            if (name.isEmpty) return _json({'error': 'Give the playlist a name.'}, 400);
            await lists.rename(list.id, name);
            said = 'Renamed to "${name.length > 80 ? name.substring(0, 80) : name}".';
          case 'hlistdelete':
            await lists.delete(list.id);
            said = 'Deleted "${list.name}".';
          case 'hlistcopy':
            if (name.isEmpty) return _json({'error': 'Give the new playlist a name.'}, 400);
            final made = await lists.create(name, list.songs);
            if (made == null) return _json({'error': 'No more playlists can be made (${KaraokePlaylists.mostLists} at most).'}, 409);
            said = 'Saved as "${made.name}".';
            savedId = null;
            body = {...body, 'id': made.id};
          case 'hlistremove':
            final i = at(body['index']);
            if (i == null) return _json({'error': 'That song is gone.'}, 404);
            await lists.remove(list.id, list.songs[i]);
          case 'hlistmove':
            final i = at(body['index']), d = body['dir'];
            if (i == null || d is! int) return _json({'error': 'That song is gone.'}, 404);
            final to = i + d.sign;
            if (to < 0 || to >= list.songs.length) return _json({'error': 'It cannot go further.'}, 409);
            await lists.move(list.id, i, d > 0 ? to + 1 : to);
          case 'hlistadd':
            final number = body['number'];
            final song = number is int ? byNumber(number) : null;
            if (song == null) return _json({'error': 'That song is not in the list.'}, 404);
            if (await lists.add(list.id, [song.path]) == 0) return _json({'error': 'It is in the playlist already (or the playlist is full).'}, 409);
            said = 'Added "${song.title}".';
        }
        if (api != 'hlistdelete') {
          final open = lists.byId('${body['id']}');
          if (open != null) {
            opened = {
              'id': open.id,
              'name': open.name,
              'songs': [
                for (final p in open.songs)
                  if (_songOf(p) case final song?) {'number': song.number, if (_shown(song.number) case final shown?) 'shown': shown, 'title': song.title, 'artist': song.artist} else {'number': _named(p).number, 'title': _named(p).title, 'artist': ''},
              ],
            };
          }
        }
      case 'hset' when body['name'] == 'passkey':
        if (!isPasskey(body['value'])) return _json({'error': 'The passkey is six digits.'}, 400);
        await setPasskey(body['value'] as String);
        said = 'The host passkey is changed.';
      case 'hset':
        final problem = await _hostSet(body['name'], body['value']);
        if (problem != null) return _json({'error': problem}, 400);
      case 'hsavequeue':
        final lists = playlists;
        if (lists == null) return _json({'error': 'Playlists cannot be saved here.'}, 409);
        final name = '${body['name'] ?? ''}'.trim();
        if (name.isEmpty) return _json({'error': 'Give the playlist a name.'}, 400);
        // (YouTube songs have a list of their own.)
        final songs = [for (final p in items) if (ytIdOf(p) == null) p];
        if (songs.isEmpty) return _json({'error': 'No songs are waiting.'}, 409);
        if (!lists.loaded) await lists.load();
        final made = await lists.create(name, songs);
        if (made == null) return _json({'error': 'No more playlists can be made (${KaraokePlaylists.mostLists} at most).'}, 409);
        said = 'Saved "$name" (${songs.length} song${songs.length == 1 ? '' : 's'}).';
        savedId = made.id;
    }
    final now = nowPlaying();
    final r = rules;
    return _json({
      'now': now == null ? null : {'title': _named(now).title, 'singer': r?.shownNow ?? reservations.nowBy, 'playing': hostControl?.playing() ?? true},
      'queue': [
        for (final path in reservations.items)
          {'number': _named(path).number, 'title': _named(path).title, 'artist': _named(path).artist, 'singer': reservations.whoOf(path, r?.hostName ?? 'Host'), 'with': ?reservations.partnerOf(path)},
      ],
      'fair': reservations.fair,
      'guests': _guests.length,
      if (tvAlone) 'tvAlone': true,
      if (takeList != null && shared.gifts.isNotEmpty)
        'gifts': [
          for (final l in shared.gifts) {'id': l.id, 'name': l.name, 'by': l.by, 'songs': l.songs.length},
        ],
      if (await passkey() == defaultPasskey) 'plainPasskey': true,
      if (r != null)
        'settings': {
          if (tvAlone) 'tvAlone': true,
          'locked': r.locked,
          'limit': r.limit,
          'fair': r.mode == QueueMode.fair,
          'scoring': r.scoring,
          'quiet': r.quietOn,
          'quietTimes': '${PartyRules.clock(r.quietFrom)} to ${PartyRules.clock(r.quietTo)}',
          'guestsRemove': r.guestsRemove,
          'guestsStop': r.guestsStop,
          'youtube': r.youtube,
          'photos': r.photos,
          'keepPhotos': r.keepPhotos,
          'guestOldPhotos': r.guestOldPhotos,
          'guestSounds': r.guestSounds,
          'guestBoo': r.guestBoo,
          if (hostControl?.volume?.call() case final v?) 'volume': (v * 100).round(),
          if (hostControl?.key?.call() case final k?) 'key': k,
          if (hostControl?.tempo?.call() case final t?) 'tempo': t,
          if (hostControl?.melody?.call() case final m?) 'melody': m,
          if (hostControl?.background?.call() case final b?) 'background': {'kind': b.kind, 'video': b.video, 'videos': b.videos},
          for (final e in _flags.entries) e.key: e.value.get(r),
          for (final e in _numbers.entries) e.key: e.value.get(r),
          for (final e in _kinds.entries) e.key: e.value.get(r),
          'quietFrom': r.quietFrom,
          'quietTo': r.quietTo,
          if (tvSound case final s?) 'tvSound': s.state(),
          'choices': {
            for (final e in _numbers.entries) e.key: e.value.choices,
            for (final e in _kinds.entries) e.key: [for (final c in e.value.choices) [c.$1, c.$2]],
          },
        },
      'board': [for (final b in r?.leaderboard() ?? const []) {'name': b.name, 'average': b.average, 'best': b.best, 'sung': b.sung}],
      if (playlists case final p?) 'lists': [for (final l in p.lists) if (l.songs.isNotEmpty) {'id': l.id, 'name': l.name, 'count': l.songs.length}],
      'said': ?said,
      'savedId': ?savedId,
      'open': ?opened,
    });
  }

  /// The switches of the rules the host's page can change mid-party (beyond the ones with a case of their own in [_hostSet]).
  static final Map<String, ({bool Function(PartyRules r) get, void Function(PartyRules r, bool v) set})> _flags = {
    'announce': (get: (r) => r.announce, set: (r, v) => r.announce = v),
    'closeAppAfter': (get: (r) => r.closeAppAfter, set: (r, v) => r.closeAppAfter = v),
    'announceSpeak': (get: (r) => r.announceSpeak, set: (r, v) => r.announceSpeak = v),
    'countdown': (get: (r) => r.countdown, set: (r, v) => r.countdown = v),
    'countToWords': (get: (r) => r.countToWords, set: (r, v) => r.countToWords = v),
    'countBreaks': (get: (r) => r.countBreaks, set: (r, v) => r.countBreaks = v),
    'instrumentalTimer': (get: (r) => r.instrumentalTimer, set: (r, v) => r.instrumentalTimer = v),
    'getReady': (get: (r) => r.getReady, set: (r, v) => r.getReady = v),
    'breakCard': (get: (r) => r.breakCard, set: (r, v) => r.breakCard = v),
    'autoScore': (get: (r) => r.autoScore, set: (r, v) => r.autoScore = v),
    'confettiAlways': (get: (r) => r.confettiAlways, set: (r, v) => r.confettiAlways = v),
    'topVotedOnly': (get: (r) => r.topVotedOnly, set: (r, v) => r.topVotedOnly = v),
    'preventDuplicates': (get: (r) => r.preventDuplicates, set: (r, v) => r.preventDuplicates = v),
    'allowFirst': (get: (r) => r.allowFirst, set: (r, v) => r.allowFirst = v),
    'shareLists': (get: (r) => r.shareLists, set: (r, v) => r.shareLists = v),
    'singerMelody': (get: (r) => r.singerMelody, set: (r, v) => r.singerMelody = v),
    'singerTune': (get: (r) => r.singerTune, set: (r, v) => r.singerTune = v),
    'bgvRotate': (get: (r) => r.bgvRotate, set: (r, v) => r.bgvRotate = v),
    'quietNoSongs': (get: (r) => r.quietNoSongs, set: (r, v) => r.quietNoSongs = v),
    'tvSounds': (get: (r) => r.tvSounds, set: (r, v) => r.tvSounds = v),
    'collageText': (get: (r) => r.collageText, set: (r, v) => r.collageText = v),
    'collageSong': (get: (r) => r.collageSong, set: (r, v) => r.collageSong = v),
    'collageSinger': (get: (r) => r.collageSinger, set: (r, v) => r.collageSinger = v),
    'collageDate': (get: (r) => r.collageDate, set: (r, v) => r.collageDate = v),
    'collageApp': (get: (r) => r.collageApp, set: (r, v) => r.collageApp = v),
  };

  /// The numbers, each with the values the phone's settings offer.
  static final Map<String, ({int Function(PartyRules r) get, void Function(PartyRules r, int v) set, List<int> choices})> _numbers = {
    'getReadySeconds': (get: (r) => r.getReadySeconds, set: (r, v) => r.getReadySeconds = v, choices: PartyRules.getReadyTimes),
    'breakSeconds': (get: (r) => r.breakSeconds, set: (r, v) => r.breakSeconds = v, choices: PartyRules.breakTimes),
    'endAfterWords': (get: (r) => r.endAfterWords, set: (r, v) => r.endAfterWords = v, choices: PartyRules.endTimes),
    'scoreDelay': (get: (r) => r.scoreDelay, set: (r, v) => r.scoreDelay = v, choices: PartyRules.scoreDelays),
    'scoreCountMs': (get: (r) => r.scoreCountMs, set: (r, v) => r.scoreCountMs = v, choices: PartyRules.scoreCounts),
    'melodyOn': (get: (r) => r.melodyOn, set: (r, v) => r.melodyOn = v, choices: PartyRules.melodyOns),
    'confetti': (get: (r) => r.confetti, set: (r, v) => r.confetti = v, choices: PartyRules.confettiAmounts),
    'confettiMs': (get: (r) => r.confettiMs, set: (r, v) => r.confettiMs = v, choices: PartyRules.confettiLengths),
    'cooldown': (get: (r) => r.cooldown, set: (r, v) => r.cooldown = v, choices: [for (var s = 0; s <= 300; s += 15) s]),
    'quietVolume': (get: (r) => r.quietVolume, set: (r, v) => r.quietVolume = v, choices: PartyRules.quietVolumes),
    'bgvEvery': (get: (r) => r.bgvEvery, set: (r, v) => r.bgvEvery = v, choices: PartyRules.bgvTimes),
  };

  /// The choices by name, each with its label.
  static final Map<String, ({String Function(PartyRules r) get, void Function(PartyRules r, String v) set, List<(String, String)> choices})> _kinds = {
    'duetTurns': (
      get: (r) => r.duetTurns.name,
      set: (r, v) => r.duetTurns = DuetTurns.values.byName(v),
      choices: [for (final t in DuetTurns.values) (t.name, t.label)],
    ),
    'ringStyle': (
      get: (r) => r.ringStyle.name,
      set: (r, v) => r.ringStyle = RingStyle.values.byName(v),
      choices: [for (final c in RingStyle.values) (c.name, c.label)],
    ),
    'scoreStyle': (
      get: (r) => r.scoreStyle.name,
      set: (r, v) => r.scoreStyle = ScoreStyle.values.byName(v),
      choices: [for (final c in ScoreStyle.values) (c.name, c.label)],
    ),
    'countStyle': (
      get: (r) => r.countStyle.name,
      set: (r, v) => r.countStyle = CountStyle.values.byName(v),
      choices: [for (final c in CountStyle.values) (c.name, c.label)],
    ),
    'scoreLevel': (
      get: (r) => r.scoreLevel.name,
      set: (r, v) => r.scoreLevel = ScoreLevel.values.byName(v),
      choices: const [('easy', 'Easy'), ('normal', 'Normal'), ('hard', 'Hard')],
    ),
  };

  /// A setting changed from the host's page, mid-party. Null when done, else what was wrong.
  Future<String?> _hostSet(Object? name, Object? value) async {
    final r = rules;
    if (r == null) return 'The settings are on the main phone only.';
    bool? on() => value is bool ? value : null;
    if (name case final String n when n.startsWith('snd.')) {
      final s = tvSound;
      if (s == null) return 'The sound settings are on the TV only.';
      return s.set(n.substring(4), value);
    }
    switch (name) {
      case 'volume':
        final set = hostControl?.setVolume;
        if (value is! int || set == null) return 'The volume cannot be changed now.';
        await set(value.clamp(0, 100) / 100);
        return null;
      case 'key':
        final change = hostControl?.changeKey;
        if (value is! int || value == 0 || change == null || hostControl?.key?.call() == null) return 'The key cannot be changed now.';
        await change(value.sign);
        return null;
      case 'melody':
        final set = hostControl?.setMelody;
        final level = _melodyLevel(value);
        if (level == null || set == null || hostControl?.melody?.call() == null) return 'This song has no melody to change.';
        await set(level);
        return null;
      case 'tempo':
        final change = hostControl?.changeTempo;
        if (value is! int || value == 0 || change == null || hostControl?.tempo?.call() == null) return 'The speed cannot be changed now.';
        await change(value.sign);
        return null;
      case 'background':
        final set = hostControl?.setBackground;
        if (value is! Map || set == null) return 'The background cannot be changed now.';
        return set('${value['kind'] ?? ''}', value['video'] as String?);
      case 'nextVideo':
        final next = hostControl?.nextVideo;
        if (next == null) return 'The background cannot be changed now.';
        return next();
      case 'quietFrom' || 'quietTo':
        if (value is! int || value < 0 || value >= 24 * 60 || value % 30 != 0) return 'That time cannot be chosen.';
        name == 'quietFrom' ? r.quietFrom = value : r.quietTo = value;
      case final String n when _flags.containsKey(n):
        if (value is! bool) return 'That cannot be chosen.';
        _flags[n]!.set(r, value);
      case final String n when _numbers.containsKey(n):
        if (value is! int || !_numbers[n]!.choices.contains(value)) return 'That cannot be chosen.';
        _numbers[n]!.set(r, value);
      case final String n when _kinds.containsKey(n):
        if (!_kinds[n]!.choices.any((c) => c.$1 == value)) return 'That cannot be chosen.';
        _kinds[n]!.set(r, value as String);
      case 'limit':
        if (value is! int || !limits.contains(value)) return 'That limit cannot be chosen.';
        r.limit = value;
      case 'fair':
        if (on() == null) return 'That cannot be chosen.';
        r.setMode(on()! ? QueueMode.fair : QueueMode.normal);
      case 'locked' || 'scoring' || 'quiet' || 'guestsRemove' || 'guestsStop' || 'youtube' || 'photos' || 'keepPhotos' || 'guestOldPhotos' || 'guestSounds' || 'guestBoo':
        final v = on();
        if (v == null) return 'That cannot be chosen.';
        switch (name) {
          case 'locked':
            r.locked = v;
          case 'scoring':
            r.scoring = v;
          case 'quiet':
            r.quietOn = v;
          case 'guestsRemove':
            r.guestsRemove = v;
          case 'guestsStop':
            r.guestsStop = v;
          case 'youtube':
            r.youtube = v;
          case 'photos':
            r.photos = v;
          case 'keepPhotos':
            r.keepPhotos = v;
          case 'guestOldPhotos':
            r.guestOldPhotos = v;
          case 'guestSounds':
            r.guestSounds = v;
          case 'guestBoo':
            r.guestBoo = v;
        }
      default:
        return 'That setting is not known.';
    }
    r.changed();
    return null;
  }

  /// A playlist as a file for the phone the host's page is on (to import into its own karaoke): each song with its name, so that phone
  /// finds it even where it has another path or number.
  Future<Response> _listFile(String? id) async {
    final list = playlists?.lists.where((l) => l.id == id).firstOrNull;
    if (list == null) return _json({'error': 'That playlist is gone.'}, 404);
    final bytes = exportKaraokePlaylists([list], (path) {
      final s = _songOf(path);
      return s == null ? (title: path.split(RegExp(r'[\\/]')).last.replaceFirst(RegExp(r'\.[^.]+$'), ''), artist: '') : (title: s.title, artist: s.artist);
    });
    final file = list.name.replaceAll(RegExp(r'[^\w\- ]+'), '').trim();
    return Response.ok(bytes, headers: {
      'content-type': 'application/json',
      'content-disposition': 'attachment; filename="karaoke playlist - ${file.isEmpty ? 'list' : file}.json"',
    });
  }

  Response _join(Map<String, dynamic> body) {
    if (rules?.locked ?? false) return _json({'error': 'The host has locked the room.'}, 403);
    if (_guests.length >= maxGuests) return _json({'error': 'The party is full.'}, 409);
    var name = (body['name'] as String? ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (name.isEmpty) return _json({'error': 'Type your name first.'}, 400);
    if (name.length > 20) name = name.substring(0, 20);
    // The same name twice would mix two guests up.
    final taken = {..._guests.values.map((n) => n.toLowerCase()), if (rules != null) rules!.hostName.toLowerCase()};
    var unique = name;
    for (var n = 2; taken.contains(unique.toLowerCase()); n++) {
      unique = '$name $n';
    }
    final token = List.generate(16, (_) => _random.nextInt(36).toRadixString(36)).join();
    _guests[token] = unique;
    _seen[token] = _now();
    guestCount.value = _guests.length;
    rules?.addSinger(unique);
    unawaited(_keep());
    return _json({'token': token, 'name': unique});
  }

  Response _songs(String words) {
    // A number, while the keypads take another machine's: it is theirs (Reyna 2835 is Smooth Criminal), not ours (our 2835 is
    // another song), as on the keypad.
    final w = words.trim();
    final m = MachineNumbers.current;
    final found = (rules?.machineNumbers ?? false) && m != null && RegExp(r'^\d+$').hasMatch(w)
        ? [for (final n in m.oursStartingWith(w)) if (byNumber(n) case final s?) s].take(40).toList()
        : search(words, 40);
    return _json({
      'songs': [for (final s in found) _songJson(s)],
    });
  }

  Response _browse(Map<String, String> q) {
    final book = songbook;
    if (book == null) return _json({'songs': const [], 'total': 0, 'pages': 1, 'letters': const []});
    final r = book.browse(by: q['by'] ?? 'title', letter: q['letter'] ?? '', page: int.tryParse(q['page'] ?? '') ?? 0);
    return _json({
      'songs': [for (final s in r.songs) _songJson(s)],
      'total': r.total,
      'pages': r.pages,
      'letters': r.letters,
    });
  }

  /// A guest takes another name. One that another guest has is free again once that guest's page has been away a minute (a
  /// guest who came back by another address has their old self there).
  Response _rename(Map<String, dynamic> body) {
    final token = body['token'];
    final me = _guests[token];
    if (me == null) return _json({'error': 'Join first.'}, 401);
    var name = '${body['name'] ?? ''}'.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (name.isEmpty) return _json({'error': 'Type your name first.'}, 400);
    if (name.length > 20) name = name.substring(0, 20);
    if (rules != null && rules!.hostName.toLowerCase() == name.toLowerCase()) return _json({'error': 'That is the host\'s name. Pick another.'}, 409);
    final now = _now();
    for (final e in _guests.entries.toList()) {
      if (e.key == token || e.value.toLowerCase() != name.toLowerCase()) continue;
      final seen = _seen[e.key];
      if (seen != null && now.difference(seen) < const Duration(minutes: 1)) return _json({'error': 'Someone here goes by that name. Pick another.'}, 409);
      // Gone: their songs are this guest's now (it was them, at another address).
      _guests.remove(e.key);
      _seen.remove(e.key);
      reservations.renameSinger(e.value, name);
      rules?.renameSinger(e.value, name);
    }
    _guests[token as String] = name;
    reservations.renameSinger(me, name);
    rules?.renameSinger(me, name);
    guestCount.value = _guests.length;
    unawaited(_keep());
    return _json({'ok': true, 'name': name});
  }

  /// A digit pressed on a guest's keypad, for the stage to say.
  /// [body] 'd': the digit pressed (empty for delete or clear), 'typed': the whole number typed now (an older page sends only
  /// 'd').
  Response _digit(Map<String, dynamic> body) {
    final who = _guests['${body['token'] ?? ''}'];
    if (who == null) return _json({'error': 'Join first.'}, 401);
    final d = '${body['d'] ?? ''}';
    final typed = body['typed'];
    final number = typed is String && RegExp(r'^[0-9]{0,6}$').hasMatch(typed) ? typed : null;
    if (!RegExp(r'^[0-9]$').hasMatch(d) && !(d.isEmpty && number != null)) return _json({'error': 'One digit.'}, 400);
    if (d.isNotEmpty) onDigit?.call(d);
    if (number != null) onTyped?.call(who, number);
    return _json({'ok': true});
  }

  /// A guest's cheer, applause or boo, while someone sings.
  Future<Response> _sound(Map<String, dynamic> body) async {
    final token = '${body['token'] ?? ''}';
    if (_guests[token] == null) return _json({'error': 'Join first.'}, 401);
    final sound = '${body['sound'] ?? ''}';
    final play = onSound;
    final r = rules;
    if (play == null || !(r?.guestSounds ?? true)) return _json({'error': 'The host turned the sounds off.'}, 403);
    if (!sounds.contains(sound) || (sound == 'boo' && !(r?.guestBoo ?? false))) return _json({'error': 'That sound is not on.'}, 403);
    if (nowPlaying() == null) return _json({'error': 'The sounds are for while someone sings.'}, 409);
    final now = _now();
    final mine = _lastSound[token];
    if (mine != null && now.difference(mine) < soundGap) {
      final wait = (soundGap - now.difference(mine)).inSeconds + 1;
      return _json({'error': 'Wait a moment before the next one.', 'wait': wait}, 429);
    }
    _lastSound[token] = now;
    // Another guest's sound is still starting: this one is let go quietly (it would only be noise).
    final any = _lastAnySound;
    if (any != null && now.difference(any) < anySoundGap) return _json({'ok': true, 'wait': soundGap.inSeconds});
    _lastAnySound = now;
    unawaited(play(sound).catchError((Object _) {}));
    return _json({'ok': true, 'wait': soundGap.inSeconds});
  }

  /// This party's collages, and those of earlier parties when the host lets guests see them.
  Future<Response> _photoList(String token) async {
    if (_guests[token] == null) return _json({'error': 'Join first.'}, 401);
    final r = rules;
    return _json({
      'now': [
        for (final p in photos.now.reversed) {'id': p.id, 'at': p.at.millisecondsSinceEpoch, 'singer': p.singer, 'title': p.title},
      ],
      if (r?.guestOldPhotos ?? false)
        'earlier': [
          for (final party in await photos.earlier())
            {'at': party.at?.millisecondsSinceEpoch, 'photos': [for (final p in party.photos) {'f': p.file, 'title': p.title}]},
        ],
    });
  }

  /// One collage, as a picture (dl=1: to save, under a name that says what it is).
  Future<Response> _photo(Map<String, String> q) async {
    if (_guests[q['token'] ?? ''] == null) return _json({'error': 'Join first.'}, 401);
    Uint8List? jpg;
    var name = 'party photo';
    if (q['id'] case final id?) {
      final p = photos.now.where((p) => '${p.id}' == id).firstOrNull;
      jpg = p?.jpg;
      if (p != null) name = [if (p.singer != null && p.singer!.isNotEmpty) p.singer!, p.title].join(' - ');
    } else if (q['f'] case final f? when rules?.guestOldPhotos ?? false) {
      jpg = await photos.earlierJpg(f);
      name = PartyPhotoBook.titleOf(f.split('/').last);
    }
    if (jpg == null) return _json({'error': 'That photo is gone.'}, 404);
    final file = name.replaceAll(RegExp(r'[^\w\- ]+'), '').trim();
    return Response.ok(jpg, headers: {
      'content-type': 'image/jpeg',
      'cache-control': 'private, max-age=3600',
      if (q['dl'] == '1') 'content-disposition': 'attachment; filename="${file.isEmpty ? 'party photo' : file}.jpg"',
    });
  }

  Response _state(String token) {
    final me = _guests[token];
    if (me == null) return _json({'error': 'Join first.'}, 401);
    _seen[token] = _now();
    // (The marks of the MP3s waiting follow what the TV has: asked again now and then.)
    if (reservations.items.any(isPartyMp3)) mp3?.refreshTv();
    final queue = [
      for (final path in reservations.items)
        () {
          final song = _songOf(path);
          final by = reservations.singerOf(path);
          final video = ytIdOf(path);
          final partner = reservations.partnerOf(path);
          return {
            'number': song?.number ?? 0,
            if (video != null) 'video': video,
            if (isPartyMp3(path)) 'mp3': path,
            if (isPartyMp3(path) && mp3 != null) 'src': mp3!.sourceOf(path).name,
            'title': song?.title ?? _named(path).title,
            'singer': partner == null ? by : reservations.whoOf(path, rules?.hostName ?? 'Host'),
            'with': ?partner,
            'mine': by == me,
            if (by == me && video == null && !isPartyMp3(path)) 'melody': reservations.melodyOf(path),
          };
        }(),
    ];
    final now = nowPlaying();
    final r = rules;
    final singerNow = r?.singerNow ?? (now != null && reservations.nowPath == now ? reservations.nowBy : null);
    final limit = r?.limit ?? perGuest;
    return _json({
      'room': room,
      'party': rules?.partyName ?? PartyRules.partyDefault,
      'me': me,
      if (readyCall != null && (readyCall == me || readyCall!.split(' & ').contains(me))) 'ready': true,
      'now': now == null
          ? null
          : {
              'title': _named(now).title,
              if (isPartyMp3(now) && mp3 != null) 'src': mp3!.sourceOf(now).name,
              'singer': r?.shownNow ?? singerNow,
              if (_mayStop(me)) 'canStop': true,
              if (_mayMelody(me)) 'melody': hostControl!.melody!()!,
              if (_mayTune(me)) 'tune': {'key': hostControl!.key!()!, 'tempo': hostControl!.tempo!()!, 'keyLimit': singerKeyLimit, 'tempoLimit': singerTempoLimit},
              'canVote': r != null && r.scoring && singerNow != null && singerNow != me && r.partnerNow != me,
              'myVote': r?.voteOf(me),
            },
      'queue': queue,
      'guests': _guests.length,
      'limit': limit,
      'youtube': _yt == null ? null : {'search': _yt!.canSearch},
      if (!(mp3?.list().isEmpty ?? true)) 'mp3s': mp3!.list().songs.length,
      'canRemove': r?.guestsRemove ?? true,
      'melodyChoice': r?.singerMelody ?? true,
      if (onSound != null && (r?.guestSounds ?? true)) 'sounds': {'boo': r?.guestBoo ?? false},
      if ((r?.photos ?? false) || photos.now.isNotEmpty || ((r?.guestOldPhotos ?? false) && photos.root != null)) 'photos': true,
      if (_sharing) 'sharing': {'lists': shared.lists.length, 'host': takeList != null},
      'last': r?.lastResult == null ? null : {'title': r!.lastResult!.title, 'singer': r.lastResult!.singer, 'score': r.lastResult!.score, 'tier': r.lastResult!.tier.title, 'line': r.lastResult!.tier.line},
    });
  }

  /// The pages of the stage, for a guest's overview, and the address this guest opened (with its QR code) to bring a friend.
  Response _overview(String token, Uri asked) {
    if (_guests[token] == null) return _json({'error': 'Join first.'}, 401);
    final pages = overview?.call() ?? const [];
    final join = '${asked.scheme}://${asked.authority}$joinPath';
    final sections = [
      for (final (:kind, :page) in pages)
        if (kind != IdleKind.join && page.rows.isNotEmpty)
          {
            'kind': kind.name,
            'heading': kind.label,
            'ranked': page.ranked,
            'rows': [
              for (final r in page.rows) {'n': r.n, 'title': r.title, 'sub': r.sub, 'end': r.end, if (!page.ranked && _shown(r.n) != null) 'shown': _shown(r.n)},
            ],
          },
    ];
    final invite = overview != null && (rules?.idlePages.contains(IdleKind.join) ?? true);
    return _json({'sections': sections, if (invite) 'join': join, if (invite) 'qr': qrSvg(join)});
  }

  /// All the lists the host keeps under the name of a guest, the newest first ([id] is the one this phone has now).
  Future<Response> _savedLists(Map<String, dynamic> body) async {
    final me = _guests[body['token']];
    if (me == null) return _json({'error': 'Join first.'}, 401);
    if (!_keepsSaved) return _json({'lists': const []});
    return _json({
      'lists': [
        for (final l in await saved.allOf(me)) {'id': l.id, 'at': l.at, 'songs': l.songs, 'here': l.id == body['id']},
      ],
    });
  }

  /// The YouTube songs, when guests may add them.
  PartyYoutube? get _yt => rules == null || rules!.youtube ? youtube : null;

  /// A song for the guests' page; `alt` is another machine's number for it ("Reyna 28419") when there is one.
  Map<String, Object?> _songJson(PartySong s) => {
        'number': s.number,
        'title': s.title,
        'artist': s.artist,
        if (MachineNumbers.current?.labelOf(s.number) case final alt?) 'alt': alt,
        if (_shown(s.number) case final shown?) 'shown': shown,
      };

  /// The number guests see for our song [n] while the keypads take another machine's numbers (null: ours, as it is).
  String? _shown(int n) {
    if (n <= 0 || !(rules?.machineNumbers ?? false) || MachineNumbers.current == null) return null;
    return shownNumber(n, machine: true);
  }

  Map<String, Object?> _ytJson(PartySong s) => {'video': ytIdOf(s.path), 'title': s.title, 'artist': s.artist};

  Response _ytSaved(String words) => _json({'songs': [for (final s in (_yt?.saved(words) ?? const <PartySong>[]).take(60)) _ytJson(s)]});

  /// When each guest asked YouTube for something last.
  final _askedAt = <String, DateTime>{};

  Future<Response> _ytFind(Map<String, dynamic> body, Future<List<PartySong>> Function(PartyYoutube yt) how) async {
    final token = body['token'];
    if (_guests[token] == null) return _json({'error': 'Join first.'}, 401);
    final yt = _yt;
    if (yt == null) return _json({'error': 'The host does not take YouTube songs now.'}, 403);
    final last = _askedAt[token], now = DateTime.now();
    if (last != null && now.difference(last).inMilliseconds < 1500) return _json({'error': 'A moment, please. Then try again.'}, 429);
    _askedAt[token as String] = now;
    try {
      return _json({'songs': [for (final s in await how(yt)) _ytJson(s)]});
    } on YtProblem catch (e) {
      return _json({'error': e.message.replaceFirst('Your key has used up its searches for today. Pasted links still play.', 'Today\'s YouTube searches are used up. Find it on YouTube and paste the link.')}, 409);
    }
  }

  /// The song a guest means: one of the list by its number, or a video.
  PartySong? _wanted(Map<String, dynamic> body) {
    final video = body['video'];
    if (video is String) return _yt?.known(video);
    final file = body['mp3'];
    if (file is String) return mp3?.known(file);
    final number = body['number'];
    return number is int ? byNumber(number) : null;
  }

  /// The song at [path] as the lists show it, also when it is not one of the songs here (a file reserved from a folder): its
  /// number when its name has one, and its name without the folder, the extension or the number.
  PartySong _named(String path) => _songOf(path) ?? PartySong(number: customNumberOf(path) ?? 0, title: songNameOf(path), artist: '', path: path);

  PartySong? _songOf(String path) {
    final video = ytIdOf(path);
    if (video != null) return youtube?.known(video) ?? PartySong(number: 0, title: 'YouTube video', artist: '', path: path);
    if (isPartyMp3(path)) return mp3?.known(path) ?? PartySong(number: 0, title: partyMp3NameOf(path).title, artist: partyMp3NameOf(path).artist, path: path);
    final tail = path.split(RegExp(r'[\\/]')).last;
    final n = int.tryParse(path.startsWith('pack:') ? path.substring(5) : (RegExp(r'^(\d{6}) - ').firstMatch(tail)?.group(1) ?? ''));
    return n == null ? null : byNumber(n);
  }

  Response _reserve(Map<String, dynamic> body) {
    final me = _guests[body['token']];
    if (me == null) return _json({'error': 'Join first.'}, 401);
    final song = _wanted(body);
    if (song == null) return _json({'error': 'That song is not in the list.'}, 404);
    final r = rules;
    if (r != null) {
      final problem = r.reserveProblem(me, song.path);
      if (problem != null) return _json({'error': problem}, 409);
    } else {
      if (reservations.items.contains(song.path)) return _json({'error': 'Someone reserved that song already.'}, 409);
      if (perGuest > 0 && reservations.items.where((p) => reservations.singerOf(p) == me).length >= perGuest) {
        return _json({'error': 'You have $perGuest songs waiting. Sing one before reserving another.'}, 409);
      }
    }
    // With or without the guide melody, as the singer chose (when the host lets singers choose): kept with the song as it goes in.
    final melody = body['melody'] is bool && (r?.singerMelody ?? true) && ytIdOf(song.path) == null && !isPartyMp3(song.path) ? body['melody'] as bool : null;
    final position = reservations.reserve(song.path, by: me, melody: melody);
    return _json({'ok': true, 'title': song.title, 'position': position});
  }

  Response _remove(Map<String, dynamic> body) {
    final me = _guests[body['token']];
    if (me == null) return _json({'error': 'Join first.'}, 401);
    final song = _wanted(body);
    if (rules != null && !rules!.guestsRemove) return _json({'error': 'The host does not let guests take songs out.'}, 403);
    if (song == null || reservations.singerOf(song.path) != me) return _json({'error': 'That is not your song.'}, 403);
    final at = reservations.items.indexOf(song.path);
    if (at >= 0) reservations.removeAt(at);
    return _json({'ok': true});
  }

  /// A guest makes their own waiting song a duet with someone ('with'; empty: sung alone again).
  Response _duet(Map<String, dynamic> body) {
    final me = _guests[body['token']];
    if (me == null) return _json({'error': 'Join first.'}, 401);
    final song = _wanted(body);
    if (song == null || reservations.singerOf(song.path) != me) return _json({'error': 'That is not your song.'}, 403);
    final partner = body['with'] is String ? (body['with'] as String).trim() : '';
    if (partner.length > 40) return _json({'error': 'That name is too long.'}, 400);
    if (partner == me) return _json({'error': 'Choose someone else to sing with.'}, 400);
    reservations.setPartner(song.path, partner);
    return _json({'ok': true});
  }

  /// The numbers here of the songs a guest saved, in their order (0: not at this host).
  Response _savedMatch(Map<String, dynamic> body) {
    if (_guests[body['token']] == null) return _json({'error': 'Join first.'}, 401);
    final numbers = saved.numbersOf(PartySaved.clean(body['songs']));
    return _json({'numbers': numbers, 'shown': [for (final n in numbers) _shown(n)]});
  }

  bool get _keepsSaved => rules?.keepSaved ?? true;

  Future<Response> _savedKeep(Map<String, dynamic> body) async {
    final me = _guests[body['token']];
    if (me == null) return _json({'error': 'Join first.'}, 401);
    final id = body['id'];
    if (_keepsSaved && id is String) await saved.keep(id, me, body['songs']);
    return _json({'ok': true});
  }

  /// The list kept for a guest of that name.
  Future<Response> _savedFind(Map<String, dynamic> body) async {
    final me = _guests[body['token']];
    if (me == null) return _json({'error': 'Join first.'}, 401);
    final list = _keepsSaved ? await saved.of(me) : null;
    if (list == null) return _json({'songs': const []});
    // Theirs for sure: one list under the name, and nobody else here goes by it ("Ana" and "Ana 2").
    String base(String n) => n.toLowerCase().replaceFirst(RegExp(r' \d+$'), '');
    final sure = (await saved.allOf(me)).length == 1 && _guests.values.where((g) => base(g) == base(me)).length == 1;
    return _json({'id': list.id, 'songs': list.songs, 'sure': sure});
  }

  bool get _sharing => rules?.shareLists ?? true;

  /// A guest shares a list, with everyone or with the host only. Only the songs that are here are kept.
  Future<Response> _shareList(Map<String, dynamic> body) async {
    final token = body['token'];
    final me = _guests[token];
    if (me == null) return _json({'error': 'Join first.'}, 401);
    final toHost = body['to'] == 'host';
    if (!_sharing || (toHost && takeList == null)) return _json({'error': 'The host does not take lists now.'}, 403);
    var name = '${body['name'] ?? ''}'.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (name.isEmpty) return _json({'error': 'Give the list a name.'}, 400);
    if (name.length > 40) name = name.substring(0, 40);
    final sent = PartySaved.clean(body['songs']);
    final numbers = saved.numbersOf(sent);
    final songs = <Map<String, Object?>>[
      for (final (i, s) in sent.indexed)
        if (s['video'] != null)
          {'video': s['video'], 'title': s['title'], 'artist': s['artist']}
        else if (byNumber(numbers[i]) case final here?)
          {'number': here.number, 'title': here.title, 'artist': here.artist, if (_shown(here.number) case final shown?) 'shown': shown},
    ];
    if (songs.isEmpty) return _json({'error': 'None of those songs are at this party.'}, 409);
    final id = List.generate(10, (_) => _random.nextInt(36).toRadixString(36)).join();
    final problem = await shared.add(SharedList(id: id, owner: token as String, by: me, name: name, songs: songs), toHost: toHost);
    return problem != null ? _json({'error': problem}, 409) : _json({'ok': true, 'songs': songs.length});
  }

  Future<Response> _unshare(Map<String, dynamic> body) async {
    final token = body['token'], id = body['id'];
    if (_guests[token] == null) return _json({'error': 'Join first.'}, 401);
    if (id is! String || !await shared.remove(id, owner: token as String)) return _json({'error': 'That is not your list.'}, 403);
    return _json({'ok': true});
  }

  /// The lists that are shared, or the songs of one.
  Response _sharedLists(Map<String, String> q) {
    final token = q['token'];
    if (_guests[token] == null) return _json({'error': 'Join first.'}, 401);
    if (q['id'] case final id?) {
      final list = _sharing ? shared.byId(id) : null;
      return list == null ? _json({'error': 'That list is not shared any more.'}, 404) : _json({'name': list.name, 'by': list.by, 'songs': list.songs});
    }
    return _json({
      'lists': [if (_sharing) for (final l in shared.lists) {'id': l.id, 'name': l.name, 'by': l.by, 'count': l.songs.length, 'mine': l.owner == token}],
    });
  }

  /// Whether [guest] sings now and may give up the turn.
  bool _mayStop(String guest) => hostControl != null && (rules?.guestsStop ?? false) && nowPlaying() != null && rules!.singerNow == guest;

  /// Whether [guest] sings now (or sings with the one who does) and may turn the guide melody on or off.
  bool _mayMelody(String guest) {
    final r = rules;
    if (r == null || !r.singerMelody || hostControl?.setMelody == null || nowPlaying() == null) return false;
    if (r.singerNow != guest && r.partnerNow != guest) return false;
    return hostControl?.melody?.call() != null;
  }

  /// A melody level from a page: 0 to 100 (%), or true/false (100/0); null when it is neither.
  static int? _melodyLevel(Object? value) => switch (value) { final int l when l >= 0 && l <= 100 => l, true => 100, false => 0, _ => null };

  /// The singer changes the guide melody: of the song they sing now ('level' 0 to 100, 'on' true/false, or neither: one step
  /// louder, 100 going to 0), or ('number') of one of their waiting songs, with it or without ('on'; null: as the setting says).
  Future<Response> _melodyOwn(Map<String, dynamic> body) async {
    final me = _guests[body['token']];
    if (me == null) return _json({'error': 'Join first.'}, 401);
    if (!(rules?.singerMelody ?? true)) return _json({'error': 'The host does not let singers change the melody.'}, 403);
    final on = body['on'];
    if (body['number'] != null || body['path'] != null) {
      final song = _wanted(body);
      if (song == null || reservations.singerOf(song.path) != me) return _json({'error': 'That is not your song.'}, 403);
      reservations.setMelody(song.path, on is bool ? on : null);
      return _json({'ok': true});
    }
    if (!_mayMelody(me)) return _json({'error': 'You are not singing now.'}, 403);
    final level = _melodyLevel(body['level']) ?? _melodyLevel(on) ?? nextMelodyLevel(hostControl!.melody!()!);
    await hostControl!.setMelody!(level);
    return _json({'ok': true, 'melody': hostControl!.melody?.call()});
  }

  /// The host's page at the plain address gives the passkey: right, it gets this party's code and key; wrong a few times in a row,
  /// no more tries for a while.
  Future<Response> _hostLogin(Map<String, dynamic> body) async {
    final wait = _passWait;
    if (wait != null && DateTime.now().isBefore(wait)) {
      return _json({'error': 'Too many wrong passkeys. Try again in ${wait.difference(DateTime.now()).inSeconds + 1} seconds.'}, 429);
    }
    if (body['pass'] != await passkey()) {
      if (++_wrongPasses >= passTries) {
        _wrongPasses = 0;
        _passWait = DateTime.now().add(passWait);
      }
      return _json({'error': 'That is not the host passkey.'}, 403);
    }
    _wrongPasses = 0;
    _passWait = null;
    return _json({'k': hostKey, 'r': room, if (_passkey == defaultPasskey) 'plainPasskey': true});
  }

  /// How far the singer may take their own song from how it was written: half steps up or down, and percent faster or slower.
  static const singerKeyLimit = 4, singerTempoLimit = 15;

  /// Said on the stage when the singer changed the key or the speed of their song (the TV shows it by itself).
  void Function(String text)? onTuned;

  /// Whether [guest] sings now (or sings with the one who does) and may change the key and speed of the song.
  bool _mayTune(String guest) {
    final r = rules, c = hostControl;
    if (r == null || !r.singerTune || c == null || nowPlaying() == null) return false;
    if (r.singerNow != guest && r.partnerNow != guest) return false;
    return c.changeKey != null && c.changeTempo != null && c.key?.call() != null && c.tempo?.call() != null;
  }

  /// The singer makes their song one step higher or lower ('what': 'key', a half step) or faster or slower ('tempo', 5 %): 'd' is 1
  /// or -1. Only a little way from how it was written ([singerKeyLimit], [singerTempoLimit]); the host's page has no such limit.
  Future<Response> _tuneOwn(Map<String, dynamic> body) async {
    final me = _guests[body['token']];
    if (me == null) return _json({'error': 'Join first.'}, 401);
    if (!(rules?.singerTune ?? true)) return _json({'error': 'The host does not let singers change the key or the speed.'}, 403);
    if (!_mayTune(me)) return _json({'error': 'You are not singing now.'}, 403);
    final what = body['what'], d = body['d'];
    if ((what != 'key' && what != 'tempo') || (d != 1 && d != -1)) return _json({'error': 'That did not make sense.'}, 400);
    final c = hostControl!;
    if (what == 'key') {
      if ((c.key!()! + (d as int)).abs() > singerKeyLimit) return _json({'error': 'That is as ${d > 0 ? 'high' : 'low'} as it goes.'}, 409);
      await c.changeKey!(d);
      final k = c.key!() ?? 0;
      onTuned?.call('$me: key ${k > 0 ? '+$k' : '$k'}');
    } else {
      if ((c.tempo!()! + 5 * (d as int)).abs() > singerTempoLimit) return _json({'error': 'That is as ${d > 0 ? 'fast' : 'slow'} as it goes.'}, 409);
      await c.changeTempo!(d);
      onTuned?.call('$me: speed ${100 + (c.tempo!() ?? 0)}%');
    }
    return _json({'ok': true, 'key': c.key!(), 'tempo': c.tempo!()});
  }

  /// The guest who sings gives up the turn: the next song plays.
  Future<Response> _stopOwn(Map<String, dynamic> body) async {
    final me = _guests[body['token']];
    if (me == null) return _json({'error': 'Join first.'}, 401);
    if (!_mayStop(me)) return _json({'error': 'You are not singing now.'}, 403);
    await hostControl!.stop();
    return _json({'ok': true});
  }

  Response _move(Map<String, dynamic> body) {
    final me = _guests[body['token']];
    if (me == null) return _json({'error': 'Join first.'}, 401);
    final dir = body['dir'];
    final song = _wanted(body);
    if (song == null || reservations.singerOf(song.path) != me) return _json({'error': 'That is not your song.'}, 403);
    if (!reservations.moveOwn(song.path, dir is num && dir < 0 ? -1 : 1, me)) return _json({'error': 'It cannot go further that way.'}, 409);
    return _json({'ok': true});
  }

  Response _report(Map<String, dynamic> body) {
    final me = _guests[body['token']];
    if (me == null) return _json({'error': 'Join first.'}, 401);
    final now = nowPlaying();
    final song = now == null ? null : _songOf(now);
    if (song == null) return _json({'error': 'No song is being sung.'}, 409);
    final reason = '${body['reason'] ?? ''}'.trim();
    onReport?.call(me, song, reason.isEmpty ? 'Other' : (reason.length > 60 ? reason.substring(0, 60) : reason));
    return _json({'ok': true});
  }

  Response _vote(Map<String, dynamic> body, String? phone) {
    final me = _guests[body['token']];
    if (me == null) return _json({'error': 'Join first.'}, 401);
    final r = rules;
    if (r == null) return _json({'error': 'Scoring is off.'}, 409);
    final score = body['score'];
    if (score is! num) return _json({'error': 'Give a score from 0 to 100.'}, 400);
    final problem = r.vote(me, score.round(), phone: phone);
    return problem == null ? _json({'ok': true}) : _json({'error': problem}, 409);
  }
}

/// A QR code as an SVG picture, black on white with a quiet border, for a page with no QR maker of its own.
String qrSvg(String text) {
  final image = QrImage(QrCode.fromData(data: text, errorCorrectLevel: QrErrorCorrectLevel.M));
  final n = image.moduleCount, size = n + 8;
  final path = StringBuffer();
  for (var y = 0; y < n; y++) {
    for (var x = 0; x < n; x++) {
      if (image.isDark(y, x)) path.write('M${x + 4} ${y + 4}h1v1h-1z');
    }
  }
  return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 $size $size" shape-rendering="crispEdges"><rect width="$size" height="$size" fill="#fff"/><path d="$path" fill="#000"/></svg>';
}
