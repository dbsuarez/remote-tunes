/// A TV's own karaoke party: no phone needed. The songs and all that goes with them are in the TV's own RemoteTunes folder; the
/// party runs here, linked to this TV's own screen (the TV connects to itself), and guests join from their phones with the QR page.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'tv_log.dart';
import '../karaoke/karaoke_engine.dart';
import '../karaoke/karaoke_reservations.dart';
import '../karaoke/karaoke_shelf.dart';
import '../karaoke/last_queue.dart';
import '../../core/protocol/library_models.dart' show RemoteLyrics;
import '../library/loudness_meter.dart' show AndroidLoudnessMeter;
import '../karaoke/party_mp3s.dart';
import '../karaoke/party_rules.dart';
import '../karaoke/party_server.dart';
import '../karaoke/party_songbook.dart';
import '../karaoke/party_stage.dart';
import '../karaoke/party_youtube.dart';
import '../karaoke/soundfont_store.dart';
import '../shell/launcher_shortcuts.dart' show leaveTheApp;
import 'tv_display_server.dart';
import 'tv_karaoke_engine.dart';
import 'tv_sound.dart';

/// The folder everything is read from on the TV (as on a phone).
const tvPartyRoot = '/storage/emulated/0/RemoteTunes';

const _onOpenKey = 'tv_party_on_open';

/// Whether the TV app opens straight into its own party (on unless turned off on the start page).
Future<bool> tvPartyOnOpen() async {
  try {
    return (await SharedPreferences.getInstance()).getBool(_onOpenKey) ?? true;
  } catch (_) {
    return true;
  }
}

Future<void> setTvPartyOnOpen(bool on) async {
  try {
    await (await SharedPreferences.getInstance()).setBool(_onOpenKey, on);
  } catch (_) {}
}

const _qrSmallKey = 'tv_party_qr_small';

/// The code guests scan, in the corner of the TV's own party: small (true) or normal. The pages keep clear of it either way.
final tvQrSmall = ValueNotifier<bool>(false);

/// Reads [tvQrSmall] as it was kept on this TV.
Future<void> loadTvQrSize() async {
  try {
    tvQrSmall.value = (await SharedPreferences.getInstance()).getBool(_qrSmallKey) ?? false;
  } catch (_) {}
}

Future<void> setTvQrSmall(bool small) async {
  tvQrSmall.value = small;
  try {
    await (await SharedPreferences.getInstance()).setBool(_qrSmallKey, small);
  } catch (_) {}
}

/// How much of the right side of the screen (in the TV's 1920 x 1080 picture) the code's corner takes, with its margins.
double tvQrRoom(bool small) => small ? 230 : 300;

/// What a TV's own party is called on the guests' page, until it is given a name in the settings.
const tvPartyName = 'Aaliyah-oke';

class TvParty {
  TvParty._(this.store, this.link, this._reservations, this._rules, this._guests);

  /// The party running on this TV (null: none).
  static final current = ValueNotifier<TvParty?>(null);

  /// The TV's sounds (the menu's Sound font): the next song plays with the one chosen.
  final SoundfontStore store;

  /// This TV, linked to itself: what the party sings on.
  final TvKaraokeEngine link;
  final KaraokeReservations _reservations;
  final PartyRules _rules;
  final PartyServer _guests;

  /// The TV's sound settings (the menu's Sound settings).
  late final TvSoundControl sound;

  /// What the TV's party menu can do.
  final control = PartyStageControl();

  /// YouTube songs (links from the guests' page, saved lists), as in a phone's party.
  final youtube = PartyYoutube();

  /// The address guests open (the QR code), looked up once the guests' page runs and again now and then (null: not yet, or no
  /// network the phones can reach).
  final join = ValueNotifier<String?>(null);

  /// The host's page (it controls the party: shown only from the menu, never on the screen by itself).
  String? host;
  Timer? _lookup;

  Future<void> _lookUp() async {
    if (_ended) return;
    _lookup?.cancel();
    String? at;
    try {
      if (!_guests.running) await _guests.start(wanted: _rules.port);
      at = (await _guests.urls()).firstOrNull;
      final h = (await _guests.hostUrls()).firstOrNull;
      if (h != null) host = h;
    } catch (e) {
      logProblem('tv party: the guests\' page addresses', e);
    }
    if (_ended) return;
    join.value = at;
    _lookup = Timer(at == null || host == null ? const Duration(seconds: 2) : const Duration(seconds: 30), () => unawaited(_lookUp()));
  }

  /// The host's page now: looked up again when it is not known yet (the guests' page started first if it has not).
  Future<String?> hostAddress() async {
    if (host == null) await _lookUp();
    return host;
  }

  /// The guests' page now, as [hostAddress].
  Future<String?> joinAddress() async {
    if (join.value == null) await _lookUp();
    return join.value;
  }

  /// The party's settings (the menu's Settings).
  PartyRules get rules => _rules;

  /// The waiting list.
  KaraokeReservations get reservations => _reservations;

  /// Starts a party on [server]'s TV with the songs of [root]. Null when it runs; else why not, in words for the screen.
  /// A test gives its own [stageFor] (its own sounds) and [guestPort].
  static Future<String?> start(
    TvDisplayServer server, {
    String root = tvPartyRoot,
    PartyStageScreen Function(TvPartyParts parts)? stageFor,
    int? guestPort,
    bool restore = false,
  }) async {
    if (current.value != null || _starting) return null;
    _starting = true;
    try {
      return await _start(server, root: root, stageFor: stageFor, guestPort: guestPort, restore: restore);
    } finally {
      _starting = false;
    }
  }

  static bool _starting = false;

  /// Looks up the words of an MP3 by its names, kept as the Library's are (set by the TV app; null: only a .lrc beside it).
  static Future<RemoteLyrics> Function(String title, String artist)? findWords;

  /// [restore]: the songs left waiting when the last party ended come back (as the settings say: not when they say never).
  static Future<String?> _start(TvDisplayServer server, {required String root, PartyStageScreen Function(TvPartyParts parts)? stageFor, int? guestPort, bool restore = false}) async {
    try {
      await loadKaraokeShelf(dataFolder: '$root/DATA', packsFolder: '$root/MyPacks', customFolder: '$root/MyKarMid');
    } catch (e) {
      logProblem('tv party: reading the songs', e);
    }
    final songs = KaraokeShelf.songs();
    if (songs.isEmpty) return 'No songs on this TV yet. Get songs from the internet (below), or copy them from a phone.';
    final reservations = KaraokeReservations();
    await loadTvQrSize();
    final rules = PartyRules(reservations: reservations, nameDefault: tvPartyName);
    await rules.load();
    if (guestPort != null) rules.port = guestPort;
    // Its MP3s: the files of RemoteTunes/MP3s (the folders in it too).
    final mp3s = PartyMp3s.of(folder: '$root/$partyMp3Kind');
    if (restore && rules.lastQueue != LastQueueMode.never) {
      final kept = await LastQueue.read();
      final known = {for (final s in songs) s.path};
      if (kept != null) reservations.putBack([for (final e in kept.entries) if (ytIdOf(e.path) != null || known.contains(e.path) || mp3s.known(e.path) != null) e]);
    }
    // The song being sung (the stage tells it): what the guests' and the host's pages show under Now singing.
    String? singing;
    final guests = PartyServer(
      reservations: reservations,
      rules: rules,
      search: KaraokeShelf.search,
      byNumber: KaraokeShelf.byNumber,
      songbook: PartySongbook(KaraokeShelf.songs),
      allSongs: KaraokeShelf.songs,
      nowPlaying: () => singing,
      remember: true,
    )
      ..tvAlone = true
      ..mp3 = PartyMp3Play(list: () => mp3s, findWords: findWords, measure: AndroidLoudnessMeter().measure, onTvAlways: true);
    // A list a guest gives the host waits on the host's page; taken, its songs go in the queue (the TV keeps no playlists).
    guests.takeList = guests.queueList;
    // The TV's sound settings, also on the host's page (Sound group).
    final sound = TvSoundControl(tryIt: server.trySound, stopTry: server.stopTry, trying: () => server.trying);
    guests.tvSound = (state: sound.state, set: sound.set);
    final TvKaraokeEngine link;
    try {
      link = await TvKaraokeEngine.connect('127.0.0.1', server.port, phoneName: TvDisplayServer.selfName, pin: server.pin, local: true);
    } catch (e) {
      logProblem('tv party: linking to itself', e);
      guests.dispose();
      rules.dispose();
      reservations.dispose();
      return 'The party could not start. Try again.';
    }
    final party = TvParty._(server.store, link, reservations, rules, guests)..sound = sound;
    final TvPartyParts parts = (
      control: party.control,
      onClose: () => unawaited(party.finish()),
      store: server.store,
      reservations: reservations,
      rules: rules,
      server: guests,
      songs: songs,
      linkedTv: () => link.link.isLost ? null : link,
      youtube: party.youtube,
      onNow: (path) => singing = path,
    );
    party._stage = (stageFor ?? _stage0)(parts);
    reservations.addListener(party._keep);
    // A phone that takes the TV ends the TV's party (the waiting list is kept for the phone's own party).
    unawaited(link.lost.then((_) => party.end()));
    current.value = party;
    // The guests' page and the host's are ready from the start (the stage starts the same server; it is started once).
    await party._lookUp();
    // The sounds are got ready now, while the first song is chosen (a big soundfont takes a slow TV half a minute). After the
    // party's own screen is up, so that comes first.
    unawaited(server.readySounds().catchError((Object e) => logProblem('tv party: getting the sounds ready', e)));
    return null;
  }

  late final PartyStageScreen _stage;

  /// The party, drawing nothing: the TV's screens show it. Kept under the TV's screens while it runs.
  Widget get stage => _stage;

  void _keep() => unawaited(LastQueue.keep(_reservations));

  bool _ended = false;

  /// Ends the party at once (the menu's End asks first, and shows the recap through [control]).
  /// The party is over (its recap closed, or counted down): it ends, and the app closes as its settings say.
  Future<void> finish() async {
    final close = _rules.closeAppAfter && !_ended;
    await end();
    if (close) await leaveTheApp();
  }

  Future<void> end() async {
    if (_ended) return;
    _ended = true;
    _reservations.removeListener(_keep);
    _lookup?.cancel();
    await LastQueue.keep(_reservations);
    if (current.value == this) current.value = null;
    // What the stage used goes once the stage is gone (see _Mount), or now when it was never drawn.
    if (!_mounted) _free();
    // Letting the link go tells the TV's screen: it goes back to its start page.
    await link.release();
  }

  bool _mounted = false;
  bool _freed = false;

  void _free() {
    if (_freed) return;
    _freed = true;
    unawaited(_guests.stop().catchError((_) {}).whenComplete(_guests.dispose));
    _rules.dispose();
    _reservations.dispose();
    join.dispose();
  }
}

/// What a TV party's stage is made of.
typedef TvPartyParts = ({
  PartyStageControl control,
  VoidCallback onClose,
  SoundfontStore store,
  KaraokeReservations reservations,
  PartyRules rules,
  PartyServer server,
  List<PartySong> songs,
  TvKaraokeEngine? Function() linkedTv,
  PartyYoutube youtube,
  ValueChanged<String?> onNow,
});

PartyStageScreen _stage0(TvPartyParts p) => PartyStageScreen(
      headless: true,
      control: p.control,
      onClose: p.onClose,
      engine: _Silent(),
      store: p.store,
      reservations: p.reservations,
      rules: p.rules,
      server: p.server,
      port: p.rules.port,
      songs: p.songs,
      linkedTv: p.linkedTv,
      youtube: p.youtube,
      onNow: p.onNow,
    );

/// Where a TV's own party runs: under the TV's screens, drawing nothing.
class TvPartyHost extends StatelessWidget {
  const TvPartyHost({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<TvParty?>(
        valueListenable: TvParty.current,
        builder: (_, party, _) => Stack(fit: StackFit.expand, children: [
          child,
          if (party != null) Offstage(key: const Key('tv-party-stage'), child: _Mount(party: party)),
        ]),
      );
}

/// The stage while it is drawn: what it used is let go after it (its own dispose comes first).
class _Mount extends StatefulWidget {
  const _Mount({required this.party});

  final TvParty party;

  @override
  State<_Mount> createState() => _MountState();
}

class _MountState extends State<_Mount> {
  @override
  void initState() {
    super.initState();
    widget.party._mounted = true;
  }

  @override
  void dispose() {
    widget.party._free();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.party.stage;
}

/// The TV's party sings only through [TvParty.link]: the stage's own engine (a phone's) makes no sound here, so that nothing plays
/// twice and a phone that takes the TV is not played over.
class _Silent implements KaraokeEngine {
  @override
  Future<void> prepare(SoundfontChoice choice) async {}
  @override
  Future<void> load(Uint8List midi) async {}
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> seek(int tick) async {}
  @override
  Future<void> setTempo(double factor) async {}
  @override
  Future<void> setGain(double gain) async {}
  @override
  Future<void> setChannelLevel(Set<int> channels, int level) async {}
  @override
  Future<KaraokeState> state() async => const KaraokeState();
  @override
  Future<void> release() async {}
}

/// The songs are read again (new ones came from the internet), for a party going on and the next one.
Future<void> reloadTvSongs({String root = tvPartyRoot}) async {
  try {
    await loadKaraokeShelf(dataFolder: '$root/DATA', packsFolder: '$root/MyPacks', customFolder: '$root/MyKarMid');
  } catch (e) {
    logProblem('tv: reading the songs again', e);
  }
}
