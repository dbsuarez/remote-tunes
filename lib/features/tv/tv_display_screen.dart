/// The TV screen: a waiting page with the four digits, then the words of the song very large. The TV's remote does everything on
/// it (see docs/26_TV_MODE.md): any arrow brings the control bar, the arrows move along it, OK presses, the media keys always work,
/// Back hides the bar, goes between the song and the library, and only lets the phone go when it is pressed twice.
library;

import 'dart:async';
import 'dart:io' show Platform;
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/network_addresses.dart';
import '../../core/screen_awake.dart';
import '../karaoke/announce_speech.dart';
import '../karaoke/karaoke_engine.dart';
import '../karaoke/duet.dart';
import '../karaoke/lyric_stage.dart';
import '../controller/discovery.dart';
import '../karaoke/midi_file.dart';
import '../karaoke/party_rules.dart' show RingStyle, ScoreStyle, SongResult;
import '../karaoke/party_panels.dart' show partyPink;
import '../karaoke/party_flow.dart' show PartyPause;
import '../karaoke/party_recap.dart' show PartyRecap, PartyRecapView;
import '../karaoke/party_stage.dart' show GetReadyBanner, MelodyNote, PartyPauseCard, PartyStroked, ReservedMark, SongTitleCard;
import '../karaoke/party_suggest.dart';
import '../karaoke/party_texts.dart';
import '../karaoke/score_card.dart';
import '../karaoke/score_sound.dart';
import '../karaoke/sound_tidy.dart' show takeSoundsTidiedNote;
import '../karaoke/soundfont_store.dart';
import '../karaoke/stage_backdrop.dart';
import '../player/server/player_advertiser.dart';
import 'cast_player.dart';
import 'tv_copy.dart';
import '../share/get_nearby_screen.dart' show showGetNearby;
import '../share/online_news.dart' show onlineCheckOn, onlineNews;
import 'tv_display_server.dart';
import 'tv_party.dart';
import 'tv_party_menu.dart';
import 'tv_home.dart';
import 'tv_log_file.dart';
import 'tv_models.dart';
import 'tv_now_playing.dart';
import 'tv_protocol.dart';
import 'tv_youtube.dart';
import 'tv_log.dart';
import 'tv_sound.dart';
import '../to_try/to_try.dart';
import '../update/update_controller.dart' show justUpdatedTo;
import '../update/update_service.dart' show MethodChannelUpdateNative;
import '../to_try/to_try_screen.dart';
import 'tv_widgets.dart' show tvDigitOf;
import '../karaoke/instrumental_ring.dart';
import '../karaoke/lyric_look.dart' show LyricLook;
import '../../core/app_orientation.dart';

/// How far the arrows and the fast keys move the song.
const tvSkipSeconds = 10.0;

/// How much of the TV's width and height the picture uses (the rest is a margin, so a TV that cuts its edges loses nothing).
const _tvSafe = 0.95;

class TvDisplayScreen extends StatefulWidget {
  const TvDisplayScreen({super.key, this.server, this.name = 'RemoteTunes TV', this.exitable = true, this.update, this.phones, this.startParty, this.autoParty = false, this.onlineNews, this.getSongs});

  /// What is new online, looked at once as the TV starts (a test gives its own; by default: if that is not turned off).
  final Future<({int files, int bytes})?> Function()? onlineNews;

  /// Get songs from the internet (a test gives its own); true when files came.
  final Future<bool> Function(BuildContext context)? getSongs;

  /// Starts the TV's own party (a test gives its own songs): null when it runs, else why not. [restore]: the songs left waiting
  /// come back.
  final Future<String?> Function(TvDisplayServer server, {bool restore})? startParty;

  /// A real TV: it opens straight into its own party when it has the songs (unless that is turned off on the start page).
  final bool autoParty;

  /// On the waiting page of a real television: the button that updates the app.
  final Widget? update;

  /// The TV's server (a test passes its own, already made); by default one is made and told to the network.
  final TvDisplayServer? server;

  /// What phones show for this TV.
  final String name;

  /// Back from the waiting page leaves (on a phone that tries the screen). On a TV it is the end of the app anyway.
  final bool exitable;

  /// Finds phones that told the network they are there (null: none looked for), for "Connect to my phone".
  final PlayerDiscovery? phones;

  @override
  State<TvDisplayScreen> createState() => _TvDisplayScreenState();
}

class _TvDisplayScreenState extends State<TvDisplayScreen> with StageBackdropHolder {
  late final TvDisplayServer _server;
  // It only listens for the remote's keys: the arrows must never land on it (it is the size of the screen, so it would be the
  // nearest thing in every direction and the ring would vanish).
  final _keys = FocusNode(debugLabel: 'tv-keys', skipTraversal: true);
  final _playFocus = FocusNode(debugLabel: 'tv-play');
  final _awake = Completer<void>();
  bool _ownsServer = false;
  bool _bar = false;
  Timer? _hide;
  List<StageLine> _lines = const [];
  Object? _linesFor;
  Object? _castLinesFor;
  List<StageLine> _castStage = const [];
  final _tokens = <String>{};
  static const _tokensKey = 'tv_tokens';
  PlayerAdvertiser? _advertiser;

  /// What the Back key closes first (a panel of the screen that is shown), set by that screen.
  bool Function()? _closePanel;
  String? _panelOf;

  /// The screen [who] says what Back closes first. A screen that goes away is told so after the next one has come: it must not
  /// take away what that one said.
  void _onBack(String who, bool Function()? closeFirst) {
    if (closeFirst == null && _panelOf != who) return;
    _panelOf = closeFirst == null ? null : who;
    _closePanel = closeFirst;
  }

  static const _skinKey = 'tv_skin';

  /// The library and the rest of the home screen show while music plays on.
  bool _browsing = false;

  /// Back was pressed where it would let the phone go: the next press does.
  bool _sure = false;
  Timer? _sureTimer;

  /// The melody level last seen, and the one shown a moment after it changed (null: nothing shown).
  int? _melodySeen;
  int? _melodyShown;
  Timer? _melodyTimer;

  /// The key and speed last seen, of the song last seen, and what shows a moment after one of them changed mid-song (a new song
  /// starting in its own key shows nothing).
  int _keySeen = 0;
  double _tempoSeen = 1;
  Object? _tuneSong;
  bool _tuneSettled = false;
  Timer? _settleTimer;
  String? _tuneShown;
  Timer? _tuneTimer;

  TvDisplay get _display => _server.display;

  /// The sound after a song.
  // The phone's score sound and cheer overlap: each takes a free player.
  final _sound = SoundMixer();

  /// New online (null: nothing, or not looked at).
  ({int files, int bytes})? _news;

  Future<({int files, int bytes})?> _lookOnline() async => widget.onlineNews != null ? widget.onlineNews!() : (await onlineCheckOn() ? await onlineNews() : null);

  /// Looks online once as the TV starts; during a party a note says so (the start page shows it on its button).
  Future<void> _newsAtStart() async {
    final news = await _lookOnline();
    if (!mounted || news == null) return;
    setState(() => _news = news);
    if (TvParty.current.value != null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
        key: const Key('tv-online-news'),
        content: Text('New songs are online (${_newsText(news)}): Menu > Get songs from the internet.', style: const TextStyle(fontSize: 26)),
        duration: const Duration(seconds: 12),
      ));
    }
  }

  /// Get songs from the internet; then looks again (and the songs are read again for a party going on).
  Future<void> _getSongs() async {
    final came = await (widget.getSongs ?? (c) => showGetNearby(c, tv: true))(context);
    if (!mounted) return;
    final news = await _lookOnline();
    if (mounted) setState(() => _news = news);
    if (came) await reloadTvSongs();
  }

  @override
  void initState() {
    super.initState();
    // Only on a TV itself (not a phone trying the screen, nor a test with its own server and no look of its own).
    if (!widget.exitable && (widget.onlineNews != null || widget.server == null)) unawaited(_newsAtStart());
    if (Platform.isAndroid) {
      unawaited(loadPartyTexts().then((changed) {
        if (changed && mounted) setState(() {});
      }));
    }
    AppOrientation.hold(this, AppOrientation.sideways);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    unawaited(ScreenAwake.during(() => _awake.future));
    final given = widget.server;
    if (given != null) {
      _server = given;
    } else {
      _ownsServer = true;
      _advertiser = BonsoirPlayerAdvertiser(type: tvServiceType);
      _server = TvDisplayServer(
        // A TV box is slower than a phone: more room for the sound, or it stutters.
        engine: MidiProEngine.forTv(tune: () => tvSound.value.synth),
        // The owner's sound settings (Party menu, Sound settings): a change starts the synthesizer again.
        sound: tvSound,
        store: SoundfontStore(),
        // For music cast from a phone.
        castPlayer: JustAudioCastPlayer(),
        say: sayAloud,
        voiceDone: voiceDoneHere,
        playSound: _sound.playUrl,
        hush: _sound.stop,
        name: widget.name,
        logOf: () => tvLogPayload(widget.name),
        versionOf: appVersionText,
        tokens: _tokens,
        onSkin: (skin) async => (await SharedPreferences.getInstance()).setString(_skinKey, jsonEncode(skinToTv(skin))),
        onTokens: (t) async => (await SharedPreferences.getInstance()).setStringList(_tokensKey, t.toList()),
        advertise: (name, port) async => _advertiser?.start(name: name, port: port, addresses: await localIpv4Addresses()),
      );
      _opened = _open();
    }
    _display.addListener(_changed);
    if (widget.autoParty) unawaited(_autoParty());
  }

  Future<void> _opened = Future.value();

  /// Opening the app: straight into the TV's own party, with the songs it has (nothing said when it has none: the start page shows).
  Future<void> _autoParty() async {
    await _opened;
    if (!mounted || !await tvPartyOnOpen() || !mounted || _display.phone != null) return;
    await _openParty();
    if (mounted && TvParty.current.value != null) _keys.requestFocus();
  }

  static Future<String?> _startTvParty(TvDisplayServer server, {bool restore = false}) => TvParty.start(server, restore: restore);

  Future<void> _open() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _tokens.addAll(prefs.getStringList(_tokensKey) ?? const []);
      // Before the first sound is made, so the synthesizer starts once with them.
      if (_ownsServer) await loadTvSound();
      // The colours the phone told last time, until it tells again.
      try {
        final saved = prefs.getString(_skinKey);
        final skin = saved == null ? null : skinFromTv(jsonDecode(saved));
        if (skin != null && mounted) setState(() => _display.skin = skin);
      } catch (_) {}
      await _server.start();
      // Just updated (the app was closed to put the new one in): it says so.
      final updated = await justUpdatedTo(MethodChannelUpdateNative());
      if (updated != null && mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(key: const Key('tv-updated'), content: Text('Updated to $updated.', style: const TextStyle(fontSize: 26)), duration: const Duration(seconds: 8)));
      }
      // The TV's own sound files (a party on the TV alone) are tidied once too.
      final tidied = await takeSoundsTidiedNote();
      if (tidied != null && mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(key: const Key('tv-sounds-tidied'), content: Text(tidied, style: const TextStyle(fontSize: 26)), duration: const Duration(seconds: 8)));
      }
    } catch (e) {
      logProblem('opening the door on the network', e);
      if (mounted) setState(() => _display.error = 'The TV could not open its door on the network.');
    }
  }

  @override
  void dispose() {
    _hide?.cancel();
    _sureTimer?.cancel();
    _melodyTimer?.cancel();
    _tuneTimer?.cancel();
    _settleTimer?.cancel();
    _display.removeListener(_changed);
    _keys.dispose();
    _playFocus.dispose();
    unawaited(_sound.dispose());
    if (!_awake.isCompleted) _awake.complete();
    AppOrientation.release(this);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    if (_ownsServer) {
      unawaited(_advertiser?.stop());
      unawaited(_server.stop());
    }
    super.dispose();
  }

  void _changed() {
    // The melody made louder or softer (the remote, the keypad, a phone): its level shows a moment, with a bar.
    final melody = _display.melody;
    if (melody != _melodySeen) {
      if (_melodySeen != null && melody != null) {
        _melodyShown = melody;
        _melodyTimer?.cancel();
        _melodyTimer = Timer(const Duration(milliseconds: 2500), () {
          if (mounted) setState(() => _melodyShown = null);
        });
      }
      _melodySeen = melody;
    }
    // The key or speed of the song being sung changed (the host, the singer on their phone, the remote): it shows a moment.
    final key = _display.key, tempo = _display.tempo, song = _display.file;
    if (!identical(song, _tuneSong)) {
      // (Just after a song came, its remembered key and speed are being set: nothing to show.)
      _tuneSettled = false;
      _settleTimer?.cancel();
      _settleTimer = Timer(const Duration(seconds: 3), () => _tuneSettled = true);
    }
    if (song != null && _tuneSettled && identical(song, _tuneSong) && (key != _keySeen || (tempo - _tempoSeen).abs() > 0.001)) {
      _tuneShown = key != _keySeen ? 'Key ${key > 0 ? '+$key' : '$key'}' : 'Speed ${(tempo * 100).round()}%';
      _tuneTimer?.cancel();
      _tuneTimer = Timer(const Duration(milliseconds: 2500), () {
        if (mounted) setState(() => _tuneShown = null);
      });
    }
    _tuneSong = song;
    _keySeen = key;
    _tempoSeen = tempo;
    if (_display.cast == null) _browsing = false;
    if (_display.phone == null) _sure = false;
    if (mounted) setState(() {});
  }

  void _show() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 6), () {
      if (mounted) _hideBar();
    });
    if (!_bar) {
      setState(() => _bar = true);
      // The ring starts on play/pause, once the bar can take the focus.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _bar) _playFocus.requestFocus();
      });
    }
  }

  void _hideBar() {
    _hide?.cancel();
    setState(() => _bar = false);
    _keys.requestFocus();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    // Opening the party: the remote waits (Back too), as a karaoke machine does while it boots.
    if (_boot != null) return KeyEventResult.handled;
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final k = event.logicalKey;
    // The recap: only Back does something (it closes it).
    if (_recapShows) {
      return k == LogicalKeyboardKey.goBack || k == LogicalKeyboardKey.escape || k == LogicalKeyboardKey.browserBack ? KeyEventResult.ignored : KeyEventResult.handled;
    }
    final casting = _display.cast != null;
    final playing = _display.file != null && !_between(_display);
    if (k == LogicalKeyboardKey.mediaPlayPause || k == LogicalKeyboardKey.mediaPlay || k == LogicalKeyboardKey.mediaPause) {
      casting ? _server.ask('toggle') : unawaited(_server.togglePlay());
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.mediaFastForward) {
      casting ? _server.ask('seekForward') : unawaited(_server.skip(tvSkipSeconds));
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.mediaRewind) {
      casting ? _server.ask('seekBack') : unawaited(_server.skip(-tvSkipSeconds));
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.mediaTrackNext) {
      _server.ask('next');
      return KeyEventResult.handled;
    }
    // The TV's own party: Menu opens its menu.
    if (k == LogicalKeyboardKey.contextMenu && TvParty.current.value != null) {
      _partyMenu();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.mediaTrackPrevious) {
      _server.ask('previous');
      return KeyEventResult.handled;
    }
    // A keyboard's number keys during a party of the phone: they type on its keypad, Enter reserves, Backspace takes one back.
    if (_display.partyOn && !_display.karaokeFromTv) {
      final digit = tvDigitOf(k);
      if (digit != null) {
        _server.ask('digit$digit');
        return KeyEventResult.handled;
      }
      final typing = '${_display.party?['typed'] ?? ''}'.isNotEmpty;
      if (typing && (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter || k == LogicalKeyboardKey.select)) {
        _server.ask('kres');
        return KeyEventResult.handled;
      }
      if (typing && (k == LogicalKeyboardKey.backspace || k == LogicalKeyboardKey.delete)) {
        _server.ask('kdel');
        return KeyEventResult.handled;
      }
    }
    // While a song is on, the first press of an arrow or OK only brings the bar; the bar's buttons take it from there.
    if (playing && !_bar && (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight || k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowDown || k == LogicalKeyboardKey.select || k == LogicalKeyboardKey.enter)) {
      _show();
      return KeyEventResult.handled;
    }
    if (_bar) _show();
    return KeyEventResult.ignored;
  }

  /// The party ended and its recap shows.
  bool get _recapShows => _display.party?['kind'] == 'recap';

  void _back() {
    // The recap: Back closes it now (the TV's own party ends at once; a phone's leaves this TV's screen).
    if (_recapShows) {
      final own = TvParty.current.value;
      _display
        ..party = null
        ..changed();
      if (own != null) unawaited(own.finish());
      return;
    }
    if (_closePanel?.call() == true) return;
    if (_display.yt != null) {
      _server.stopYt();
      return;
    }
    if (_bar) {
      _hideBar();
    } else if (_display.file != null && _display.karaokeFromTv) {
      unawaited(_server.leaveSong());
    } else if (TvParty.current.value != null) {
      // The TV's own party: Back opens its menu (its End asks), never lets the party go by a press too many.
      _partyMenu();
    } else if (_display.cast != null && _display.phone != null) {
      setState(() => _browsing = !_browsing);
    } else if (_display.phone != null) {
      _letGo();
    } else if (widget.exitable) {
      // pop(), not maybePop(): this screen's PopScope refuses a pop, which would only call _back again, for ever.
      Navigator.of(context).pop();
    } else {
      SystemNavigator.pop();
    }
  }

  bool _menuOpen = false;

  void _partyMenu() {
    final party = TvParty.current.value;
    if (party == null || _menuOpen) return;
    _menuOpen = true;
    unawaited(showTvPartyMenu(context, party).whenComplete(() {
      _menuOpen = false;
      if (mounted) _keys.requestFocus();
    }));
  }

  String? _whyNot;

  /// The TV's party is being opened, like a karaoke machine booting: reading the songs, then getting the sounds ready (a big
  /// soundfont takes a slow TV half a minute). A loading screen covers everything, and the remote waits (null: not opening).
  _Boot? _boot;

  /// Opens the TV's own party behind the loading screen; the party shows once its songs are read and its sounds are ready.
  /// Null when it runs; else why not (the start page shows again).
  Future<String?> _openParty({bool restore = false}) async {
    if (_boot != null) return null;
    setState(() => _boot = _Boot.songs);
    try {
      final why = await (widget.startParty ?? _startTvParty)(_server, restore: restore);
      if (why != null || !mounted) return why;
      setState(() => _boot = _Boot.sounds);
      try {
        await _server.readySounds();
      } catch (e) {
        logProblem('tv: getting the sounds ready', e);
      }
      return null;
    } finally {
      if (mounted) setState(() => _boot = null);
    }
  }

  void _keysBack() {
    if (mounted) _keys.requestFocus();
  }

  /// The start page's Start a party: the TV's own party, with the songs in its RemoteTunes folder.
  Future<void> _startParty() async {
    if (_boot != null) return;
    setState(() => _whyNot = null);
    final why = await _openParty(restore: true);
    if (!mounted) return;
    setState(() => _whyNot = why);
    // The button goes with the start page: the remote's keys come back to the screen (Menu, Back, the numbers).
    if (why == null) _keys.requestFocus();
  }

  /// Lets the phone go, when asked twice: a press of Back too many must not end the party.
  void _letGo() {
    _sureTimer?.cancel();
    if (_sure) {
      _sure = false;
      unawaited(_server.disconnect());
      return;
    }
    setState(() => _sure = true);
    _sureTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _sure = false);
    });
  }

  /// The bar's Stop button.
  void _stopSong() {
    _hideBar();
    if (_display.karaokeFromTv) {
      unawaited(_server.leaveSong());
    } else {
      _letGo();
    }
  }

  /// What the home screen asks of the phone; a song chosen there is shown.
  void _askFromHome(String what, [Map<String, Object?> more = const {}]) {
    _server.ask(what, more);
    if (_browsing && (what == 'open' || what == 'playAll')) setState(() => _browsing = false);
  }

  List<StageLine> _linesOf(TvDisplay d) {
    // A party's MP3: its timed words, a line at a time.
    if (d.mp3Lines case final m?) return [for (final (ms, text) in m) StageLine.whole(ms, text)];
    final file = d.file;
    if (file == null) return const [];
    return duetLinesFrom([
      for (final l in file.lines) StageLine([for (final w in l.words) StageWord((file.secondsAt(w.tick) * 1000).round(), w.text)]),
    ], d.duet);
  }

  @override
  Widget build(BuildContext context) {
    final d = _display;
    final file = d.file;
    final from = d.mp3Lines ?? file;
    if (!identical(from, _linesFor)) {
      _linesFor = from;
      _lines = _linesOf(d);
    }
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _boot == null) _back();
      },
      child: Focus(
        focusNode: _keys,
        autofocus: true,
        onKeyEvent: _onKey,
        child: Scaffold(
          backgroundColor: Colors.black,
          // Every TV screen is laid out as a 1920 x 1080 picture and scaled to fit, inside a margin: a TV may show less
          // than its whole panel (overscan) and may count its pixels differently, and nothing must be cut off.
          body: Center(
            child: FractionallySizedBox(
              widthFactor: _tvSafe,
              heightFactor: _tvSafe,
              child: FittedBox(
                key: const Key('tv-fit'),
                fit: BoxFit.contain,
                child: ClipRect(
                  child: SizedBox(
                    width: 1920,
                    height: 1080,
                    // What is inside is told the size of the picture, not of the panel, and that letters are as large as drawn: a TV
                    // set to large letters would push the buttons and the words out of it. And the party moves: TV boxes come with their
                    // transition animations off (a Mi Box does), which Flutter takes for "no animations" — no count-up, no confetti.
                    child: MediaQuery(
                      data: MediaQuery.of(context).copyWith(size: const Size(1920, 1080), textScaler: TextScaler.noScaling, padding: EdgeInsets.zero, viewPadding: EdgeInsets.zero, viewInsets: EdgeInsets.zero, disableAnimations: false),
                      child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _body(d, file),
                        if (d.party != null && d.yt == null && d.cast == null) _PartyOverlay(key: ValueKey('${d.party!['kind']}-${d.party!['kind'] == 'typing' ? '' : d.party!['title']}-${d.party!['score']}'), party: d.party!, own: TvParty.current.value, look: d.lyricLook),
                        // The photos of the song just sung, over everything until the phone takes them away.
                        if (d.collage != null && d.yt == null && d.cast == null)
                          IgnorePointer(
                            child: ColoredBox(
                              color: Colors.black54,
                              child: Center(
                                child: Container(
                                  key: const Key('tv-collage'),
                                  margin: const EdgeInsets.all(90),
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 40)]),
                                  child: ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.memory(d.collage!, gaplessPlayback: true)),
                                ),
                              ),
                            ),
                          ),
                        if (d.copy != null) _CopyBanner(copy: d.copy!),
                        if (d.loadingSounds) const _SoundsNote(),
                        if (_melodyShown case final level? when d.file != null) _MelodyOsd(level: level),
                        if (_tuneShown case final text? when d.file != null && _melodyShown == null) _TuneOsd(text: text),
                        if (_boot case final step?) _BootScreen(step: step, name: _server.name),
                        if (_sure)
                          const Align(
                            alignment: Alignment.topCenter,
                            child: Padding(
                              padding: EdgeInsets.all(16),
                              child: Chip(key: Key('tv-sure'), label: Padding(padding: EdgeInsets.all(8), child: Text('Press Back again to disconnect the phone', style: TextStyle(fontSize: 30)))),
                            ),
                          ),
                        // The song goes on while a phone whose line broke is waited for.
                        if (d.away)
                          const Align(
                            alignment: Alignment.topCenter,
                            child: Padding(
                              padding: EdgeInsets.all(12),
                              child: Chip(key: Key('tv-away'), avatar: Icon(Icons.sync_rounded, size: 18), label: Text('Looking for the phone…')),
                            ),
                          ),
                      ],
                    ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// What the TV shows: a Tube-oke video, music of the phone, a karaoke song, the home screen (the phone is there and has something to
  /// choose from) or the page that waits for a phone.
  Widget _body(TvDisplay d, MidiFile? file) {
    final body = _bodyOf(d, file);
    final waiting = body is _Waiting;
    // The start page's button had the remote: once the page goes, the remote's keys come back to the screen.
    if (_waitingShown && !waiting) WidgetsBinding.instance.addPostFrameCallback((_) => _keysBack());
    _waitingShown = waiting;
    return body;
  }

  bool _waitingShown = false;

  Widget _bodyOf(TvDisplay d, MidiFile? file) {
    if (d.yt != null) return TvYoutube(key: ValueKey(d.yt), yt: d.yt!, skin: d.skin, onStop: _server.stopYt, onNote: _server.log.add, onEvent: _server.ytSaid, pauses: _server.ytPauses, volumes: _server.ytVolumes, registerBack: (f) => _onBack('yt', f));
    if (d.cast != null && !_browsing) return _castView(d);
    if (d.cast == null && (file != null || d.party != null || d.mp3Lines != null)) return _song(d);
    if (d.phone != null && (d.rows != null || d.cast != null)) return TvHome(display: d, onAsk: _askFromHome, onLog: () => unawaited(_server.sendLog()), onSing: _server.singFromTv, onNowPlaying: () => setState(() => _browsing = false), onDisconnect: () => unawaited(_server.disconnect()), registerBack: (f) => _onBack('home', f));
    return _Waiting(name: _server.name, pin: _server.pin, error: d.error, onParty: widget.exitable ? null : _startParty, onGetSongs: widget.exitable ? null : _getSongs, news: _news, whyNot: _whyNot, onLeave: widget.exitable ? _back : null, update: widget.update, phones: widget.phones, call: _server.callPhone, room: _server.room);
  }

  /// Music from the phone: the now-playing screen (see `tv_now_playing.dart`). The remote's buttons ask the phone.
  Widget _castView(TvDisplay d) {
    if (!identical(d.castLines, _castLinesFor)) {
      _castLinesFor = d.castLines;
      _castStage = [for (final (ms, text) in d.castLines) StageLine.whole(ms, text)];
    }
    return TvNowPlaying(
      display: d,
      onAsk: _server.ask,
      hasWords: _castStage.isNotEmpty,
      registerBack: (f) => _onBack('cast', f),
      lyrics: (context) => ProviderScope(
        overrides: [stagePartsProvider.overrideWithValue((upright: _noParts, sideways: _noParts))],
        child: LyricStage(
          key: const Key('tv-cast-words'),
          lines: _castStage,
          position: d.position,
          backdrop: backdrop,
          onBackdrop: changeBackdrop,
          onBackdropSettings: reloadBackdrop,
          onClose: () {},
          emptyText: '',
        ),
      ),
    );
  }

  /// Between two songs of a party: only the background is behind what the party shows.
  static bool _between(TvDisplay d) => const {'idle', 'wait', 'next'}.contains(d.party?['kind']);

  /// How much larger than on a phone the two rows are.
  static const _rowScale = 1.7;

  /// How high the bar with the buttons is.
  static const _barRoom = 112.0;

  Widget _song(TvDisplay d) {
    final file = d.file;
    final title = d.songTitle.isNotEmpty ? d.songTitle : file?.title ?? '';
    final artist = d.songTitle.isNotEmpty ? d.songArtist : file?.artist ?? '';
    final behind = (d.bgv == null ? backdrop : backdrop.copyWith(kind: d.bgvPicture ? BackdropKind.picture : BackdropKind.video, path: d.bgv, fit: BackdropFit.fill, zoom: 1, dx: 0, dy: 0)).copyWith(layout: d.look.layout, effect: d.look.effect, holdMs: d.look.holdMs, dim: d.look.dim);
    final singing = (file != null || d.mp3Lines != null) && !_between(d);
    final rows = behind.layout == StageLayout.twoLines;
    return Stack(
      fit: StackFit.expand,
      children: [
        // The stage shows only the words and the song's name at the start: the TV has no touch and its own bar.
        if (rows || !singing) StageBackdropView(backdrop: behind.copyWith(layout: StageLayout.twoLines)),
        if (singing && rows)
          if (_lines.isEmpty)
            // (An MP3 without timed words shows only the background.)
            d.mp3Lines != null ? const SizedBox.shrink() : Center(child: PartyStroked(partyText('no_words'), size: 48))
          else
            Align(
              alignment: Alignment.bottomCenter,
              // They rise above the buttons while those are up.
              child: AnimatedPadding(
                duration: const Duration(milliseconds: 200),
                padding: EdgeInsets.only(bottom: _bar ? _barRoom : 0),
                child: StageTwoLines(key: const Key('tv-two-rows'), lines: _lines, position: d.position, dim: behind.dim, look: d.lyricLook, effect: behind.effect, hold: Duration(milliseconds: behind.holdMs), fontScale: _rowScale, breakMs: d.partyWords.breakMs, dots: d.partyWords.dots),
              ),
            ),
        // A party's title card as the song starts: its number, name, artist and singer, until the first lines come in.
        if (d.partyIntro case final c? when singing && rows)
          IgnorePointer(
            child: ValueListenableBuilder<int>(
              valueListenable: d.position,
              builder: (_, ms, child) => AnimatedOpacity(key: const Key('tv-party-intro'), duration: const Duration(milliseconds: 700), opacity: ms < c.ms ? 1 : 0, child: child),
              child: Align(
                alignment: const Alignment(0, -0.3),
                child: Padding(padding: const EdgeInsets.symmetric(horizontal: 96), child: SongTitleCard(number: c.number, title: c.title, artist: c.artist, singer: c.singer, scale: 2.2)),
              ),
            ),
          )
        else if (singing && rows && d.party == null && title.isNotEmpty)
          IgnorePointer(
            child: ValueListenableBuilder<int>(
              valueListenable: d.position,
              builder: (_, ms, child) => AnimatedOpacity(duration: const Duration(milliseconds: 700), opacity: ms < 8000 ? 1 : 0, child: child),
              child: Align(alignment: const Alignment(0, -0.3), child: _SongName(key: const Key('tv-song-intro'), title: title, artist: artist)),
            ),
          ),
        if (singing && !rows) ProviderScope(
          overrides: [
            stagePartsProvider.overrideWithValue((upright: _onlyIntro, sideways: _onlyIntro)),
          ],
          child: LyricStage(
            lines: _lines,
            position: d.position,
            backdrop: behind,
            onBackdrop: changeBackdrop,
            onBackdropSettings: reloadBackdrop,
            onClose: () {},
            title: title,
            introTitle: title,
            introArtist: artist,
            emptyText: 'This song has no words in it.',
            look: d.lyricLook,
          ),
        ),
        // The guide melody is on: a note in the top right corner while the song plays.
        if (singing && d.mp3Lines == null) Positioned(right: 44, top: 36, child: IgnorePointer(child: MelodyNote(on: (d.melody ?? 0) > 0, size: 30))),
        if (singing && d.kNext.isNotEmpty)
          Positioned(
            left: 48,
            right: (d.melody ?? 0) > 0 ? 96 : 48,
            top: 36,
            child: IgnorePointer(
              // How many wait (the outlined R, as on the phone's stage), then the next song.
              child: Row(children: [
                ReservedMark(count: d.kNext.length, size: 28, padding: const EdgeInsets.only(right: 20)),
                Expanded(
                  child: Text(
                    'Next:  ${d.kNext.first}${d.kNext.length > 1 ? '   (+${d.kNext.length - 1} more)' : ''}',
                    key: const Key('tv-song-next'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w700, shadows: [Shadow(blurRadius: 6), Shadow(blurRadius: 12)]),
                  ),
                ),
              ]),
            ),
          ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: AnimatedSlide(
            duration: const Duration(milliseconds: 200),
            offset: _bar ? Offset.zero : const Offset(0, 1.2),
            child: _TvBar(display: d, server: _server, visible: _bar, playFocus: _playFocus, onBack: _stopSong, onMenu: TvParty.current.value == null ? null : _partyMenu),
          ),
        ),
      ],
    );
  }

  static const _onlyIntro = StageParts({StagePart.intro});
  static const _noParts = StageParts({});
}

/// "Connect to my phone": the phones of the network that are awake, each a button. The phone must have paired with this TV once.
class _Phones extends StatefulWidget {
  const _Phones({required this.discovery, required this.call});

  final PlayerDiscovery discovery;
  final Future<String> Function(String host, int port) call;

  @override
  State<_Phones> createState() => _PhonesState();
}

class _PhonesState extends State<_Phones> {
  StreamSubscription<List<DiscoveredPlayer>>? _sub;
  List<DiscoveredPlayer> _found = const [];
  String? _said;

  @override
  void initState() {
    super.initState();
    _sub = widget.discovery.discover().listen((l) {
      if (mounted) setState(() => _found = l);
    }, onError: (Object _) {});
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }

  Future<void> _call(DiscoveredPlayer p) async {
    setState(() => _said = 'Asking ${p.name}…');
    final said = await widget.call(p.host, p.port);
    if (mounted) setState(() => _said = said);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Column(
      key: const Key('tv-phones'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(_found.isEmpty ? 'Or open RemoteTunes on your phone and it shows up here.' : 'Or connect to a phone that is awake:', style: theme.titleLarge?.copyWith(color: Colors.white70), textAlign: TextAlign.center),
        const SizedBox(height: 12),
        Wrap(
          spacing: 16,
          runSpacing: 12,
          alignment: WrapAlignment.center,
          children: [
            for (var i = 0; i < _found.length; i++)
              FilledButton.tonalIcon(
                key: Key('tv-phone-$i'),
                onPressed: () => _call(_found[i]),
                icon: const Icon(Icons.phone_android_rounded, size: 36),
                label: Text(_found[i].name, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
                style: ButtonStyle(
                  padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 28, vertical: 18)),
                  side: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.focused) ? const BorderSide(color: Colors.white, width: 5) : null),
                  backgroundColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.focused) ? const Color(0xFF6C4DFF) : Colors.white24),
                  foregroundColor: const WidgetStatePropertyAll(Colors.white),
                ),
              ),
          ],
        ),
        if (_said != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_said!, key: const Key('tv-phone-said'), style: theme.titleLarge?.copyWith(color: Colors.amberAccent), textAlign: TextAlign.center)),
      ],
    );
  }
}

/// The name of a song and its artist, large, in the middle.
class _SongName extends StatelessWidget {
  const _SongName({super.key, required this.title, required this.artist});

  final String title;
  final String artist;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 96),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PartyStroked(title, size: 96, maxLines: 2),
            if (artist.isNotEmpty) ...[const SizedBox(height: 12), PartyStroked(artist, size: 60, color: const Color(0xFFFFC107), maxLines: 2)],
          ],
        ),
      );
}

/// What the party stage on the phone shows around a song, drawn over the TV: the list of songs while nobody types (or the number being
/// typed), who sings next, the countdown and the score.
/// Under the recap: when the party closes (counted down, on the TV's own party) and how to close it now.
class _RecapClosing extends StatefulWidget {
  const _RecapClosing({required this.name, this.seconds});

  final String name;

  /// Seconds until the party closes by itself (null: not known here, a phone's party).
  final int? seconds;

  @override
  State<_RecapClosing> createState() => _RecapClosingState();
}

class _RecapClosingState extends State<_RecapClosing> {
  Timer? _tick;
  int _left = 0;

  @override
  void initState() {
    super.initState();
    _restart();
  }

  @override
  void didUpdateWidget(_RecapClosing old) {
    super.didUpdateWidget(old);
    if (old.seconds != widget.seconds) _restart();
  }

  void _restart() {
    _tick?.cancel();
    _left = widget.seconds ?? 0;
    if (widget.seconds == null) return;
    _tick = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() => _left = (_left - 1).clamp(0, 1 << 20));
      if (_left == 0) t.cancel();
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const small = TextStyle(color: Colors.white60, fontSize: 24, fontWeight: FontWeight.w600);
    if (widget.seconds == null) return const Text('Press Back to close', style: small);
    final name = widget.name.trim().isEmpty ? 'The party' : widget.name.trim();
    return Column(
      key: const Key('tv-recap-closing'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('$name is closing in $_left', style: const TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        const Text('Press Back to close now', style: small),
      ],
    );
  }
}

class _PartyOverlay extends StatelessWidget {
  const _PartyOverlay({super.key, required this.party, this.own, this.look = const LyricLook()});

  final Map<String, Object?> party;

  /// The words' look (the instrumental timer takes their colour).
  final LyricLook look;

  /// The TV's own party (null: a phone's): the select page also shows how guests join and where the menu is.
  final TvParty? own;

  @override
  Widget build(BuildContext context) {
    // The party ended: the night in one screen.
    if (party['kind'] == 'recap') {
      final recap = PartyRecap.fromJson(party);
      if (recap != null) {
        return ColoredBox(
          key: const Key('tv-party-recap'),
          color: Colors.black.withValues(alpha: 0.88),
          child: Column(
            children: [
              Expanded(child: Center(child: Transform.scale(scale: 2, child: PartyRecapView(recap: recap)))),
              Padding(
                padding: const EdgeInsets.only(bottom: 36),
                child: _RecapClosing(name: '${party['name'] ?? ''}', seconds: (party['closesIn'] as num?)?.toInt()),
              ),
            ],
          ),
        );
      }
    }
    final score = party['kind'] == 'score';
    String text(String k) => '${party[k] ?? ''}';
    final Widget? over = switch (party['kind']) {
      'wait' => _SongName(key: const Key('tv-party-wait'), title: text('title'), artist: text('artist')),
      'next' => Column(
          key: const Key('tv-party-next'),
          mainAxisSize: MainAxisSize.min,
          children: [
            PartyStroked(partyText('next_up'), size: 60, color: Color(0xFFFFC107)),
            const SizedBox(height: 12),
            PartyStroked(text('singer'), size: 150, color: partyPink),
            _SongName(title: text('title'), artist: text('artist')),
          ],
        ),
      'count' => PartyStroked(text('n'), key: const Key('tv-party-count'), size: 320, color: const Color(0xFFFFC107)),
      _ => null,
    };
    // While a song is sung: a number being typed (at the top, clear of the words) and the instrumental timer (in the corner).
    if (party['kind'] == 'typing' || party['kind'] == 'music') {
      final left = (party['left'] as num?)?.toInt();
      return IgnorePointer(
        child: Stack(fit: StackFit.expand, children: [
          if (party['kind'] == 'typing')
            Align(
              alignment: const Alignment(0, -0.85),
              child: Container(
                key: const Key('tv-party-typing'),
                padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 16),
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(28)),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  // A guest typing on their phone: whose number it is.
                  if (text('by').isNotEmpty) PartyStroked(partyText('choosing', {'name': text('by')}), key: const Key('tv-typing-by'), size: 40),
                  PartyStroked(text('typed').padLeft(6, '0'), size: 110, color: partyPink),
                  if (text('title').isNotEmpty) _SongName(title: text('title'), artist: text('artist')),
                ]),
              ),
            ),
          if (left != null)
            Align(alignment: const Alignment(0.93, -0.82), child: InstrumentalRing(key: const Key('tv-music-ring'), left: left, of: (party['of'] as num?)?.toInt() ?? left, size: 170, style: RingStyle.values.asNameMap()[party['ringStyle']] ?? RingStyle.classic, colour: ringColourOf(look))),
          // Near the end: the next singer called to get ready (not while a number is typed: that has the top).
          if (party['ready'] case final Map<String, Object?> r when party['kind'] == 'music')
            Align(
              alignment: const Alignment(0, -0.82),
              child: GetReadyBanner(key: const Key('tv-get-ready'), scale: 2, singer: '${r['singer'] ?? ''}', title: '${r['title'] ?? ''}'),
            ),
          // A long break in the singing: the song, the singer and who is next (not while a number is typed: that has the top).
          if (party['pause'] case final Map<String, Object?> p when party['kind'] == 'music')
            Align(
              alignment: const Alignment(0, -0.4),
              child: PartyPauseCard(
                key: const Key('tv-party-pause'),
                scale: 2,
                pause: PartyPause(title: '${p['title'] ?? ''}', artist: '${p['artist'] ?? ''}', singer: '${p['singer'] ?? ''}', next: p['next'] as String?),
              ),
            ),
        ]),
      );
    }
    // The countdown stays clear of the words below it.
    if (over != null) return IgnorePointer(child: Align(alignment: Alignment(0, party['kind'] == 'count' ? -0.45 : 0), child: over));
    final typed = text('typed');
    final page = score || typed.isNotEmpty ? null : IdlePage.fromJson(party);
    final shown = ColoredBox(
      key: const Key('tv-party'),
      color: Colors.black.withValues(alpha: score ? 0.82 : 0.35),
      child: Center(
        child: score
            ? Transform.scale(
                scale: 2.2,
                child: SizedBox(
                  width: 1920 / 2.2,
                  height: 1080 / 2.2,
                  child: PartyScoreCard(
                    result: SongResult(singer: '${party['singer'] ?? ''}', title: '${party['title'] ?? ''}', score: (party['score'] as num?)?.toInt() ?? 0, votes: (party['votes'] as num?)?.toInt() ?? 0, badge: party['badge'] as String?),
                    hint: '',
                    onTap: () {},
                    // As the phone's party settings say (an older phone says nothing: the usual).
                    countFor: Duration(milliseconds: (party['countMs'] as num?)?.toInt() ?? 4000),
                    // (An older phone says nothing: its count-up.)
                    style: ScoreStyle.values.asNameMap()[party['style']] ?? ScoreStyle.countUp,
                    confetti: (party['confetti'] as num?)?.toInt() ?? 70,
                    confettiFor: Duration(milliseconds: (party['confettiMs'] as num?)?.toInt() ?? 6000),
                    confettiAlways: party['confettiAlways'] == true,
                    // A box that stops drawing as the song ends: the count and the confetti wait for it, not the clock.
                    longestStep: const Duration(milliseconds: 200),
                    onDone: (pause) => TvLog.instance.add('score shown, longest pause in drawing ${pause.inMilliseconds} ms'),
                  ),
                ),
              )
            // Nobody types: a page over the whole screen.
            : page != null
            ? AnimatedSwitcher(
                duration: const Duration(milliseconds: 500),
                // The TV's own party: a list keeps clear of the code in the corner (as large as it is set).
                child: own == null || page.qr != null
                    ? IdlePageView(key: ValueKey('${party['heading']}${party['rows']}'), page: page)
                    : ValueListenableBuilder<bool>(
                        key: ValueKey('${party['heading']}${party['rows']}'),
                        valueListenable: tvQrSmall,
                        builder: (_, small, _) => IdlePageView(page: page, endGap: tvQrRoom(small)),
                      ),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(typed.isNotEmpty && text('by').isNotEmpty ? partyText('choosing', {'name': text('by')}) : partyText('select_song'), key: const Key('tv-party-select'), style: const TextStyle(color: Color(0xFFFF2D95), fontSize: 96, fontWeight: FontWeight.w900, shadows: [Shadow(blurRadius: 8)])),
                  const SizedBox(height: 12),
                  if (typed.isNotEmpty) ...[
                    PartyStroked(typed.padLeft(6, '0'), key: const Key('tv-party-typed'), size: 190, color: partyPink),
                    if (text('title').isNotEmpty) _SongName(title: text('title'), artist: text('artist')),
                  ],
                  if (own != null && typed.isEmpty) const _OwnPartyHint(),
                ],
              ),
      ),
    );
    // The big "scan to join" page has the code already: no small one in the corner then.
    if (own == null || score || page?.qr != null) return shown;
    // The TV's own party: the code to join stays in the corner between songs.
    return Stack(fit: StackFit.expand, children: [
      shown,
      Positioned(right: 40, bottom: 40, child: _JoinCorner(join: own!.join)),
    ]);
  }
}

/// Under "Select a Song" in the TV's own party: how to choose, and where the menu is.
class _OwnPartyHint extends StatelessWidget {
  const _OwnPartyHint();

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.only(top: 20),
        child: Text('Type a song number with the remote  ·  Back: the party menu', key: Key('tv-party-hint'), style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w600, shadows: [Shadow(blurRadius: 8)])),
      );
}

/// The code guests scan to pick songs from their phones, in the corner (nothing until the address is known).
class _JoinCorner extends StatelessWidget {
  const _JoinCorner({required this.join});

  final ValueNotifier<String?> join;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: tvQrSmall,
        builder: (_, small, _) => ValueListenableBuilder<String?>(
          valueListenable: join,
          builder: (_, at, _) => at == null
              ? const SizedBox.shrink()
              : Container(
                  key: const Key('tv-party-qr'),
                  padding: EdgeInsets.all(small ? 8 : 12),
                  decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(16)),
                  // A set width (the pages keep that much clear, see tvQrRoom): the words shrink to fit it.
                  width: small ? 160 : 230,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Container(color: Colors.white, padding: EdgeInsets.all(small ? 6 : 8), child: QrImageView(data: at, size: small ? 110 : 170, padding: EdgeInsets.zero)),
                    SizedBox(height: small ? 6 : 8),
                    FittedBox(fit: BoxFit.scaleDown, child: Text(small ? 'Scan to pick' : 'Scan to pick songs', style: TextStyle(color: Colors.white, fontSize: small ? 17 : 22, fontWeight: FontWeight.w700))),
                    FittedBox(fit: BoxFit.scaleDown, child: Text(at.replaceFirst('http://', ''), style: TextStyle(color: const Color(0xFFFFC107), fontSize: small ? 14 : 18))),
                  ]),
                ),
        ),
      );
}

/// The switch for opening straight into the party (on: the TV app starts its party by itself when it opens).
class _OnOpen extends StatefulWidget {
  const _OnOpen();

  @override
  State<_OnOpen> createState() => _OnOpenState();
}

class _OnOpenState extends State<_OnOpen> {
  bool? _on;

  @override
  void initState() {
    super.initState();
    tvPartyOnOpen().then((v) {
      if (mounted) setState(() => _on = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    final on = _on;
    if (on == null) return const SizedBox.shrink();
    return TextButton.icon(
      key: const Key('tv-party-auto'),
      onPressed: () async {
        await setTvPartyOnOpen(!on);
        if (mounted) setState(() => _on = !on);
      },
      icon: Icon(on ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded, color: Colors.white, size: 30),
      label: const Text('Open straight into the party', style: TextStyle(color: Colors.white, fontSize: 22)),
      style: ButtonStyle(side: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.focused) ? const BorderSide(color: Colors.white, width: 3) : null)),
    );
  }
}

String _newsText(({int files, int bytes}) n) => '${n.files} ${n.files == 1 ? 'file' : 'files'}, ${sizeText(n.bytes)}';

/// The start page's first button: the remote is on it from the start.
class _StartParty extends StatefulWidget {
  const _StartParty({required this.onPressed});

  final VoidCallback onPressed;

  @override
  State<_StartParty> createState() => _StartPartyState();
}

class _StartPartyState extends State<_StartParty> {
  final _focus = FocusNode(debugLabel: 'tv start party');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FilledButton.icon(
        key: const Key('tv-start-party'),
        focusNode: _focus,
        onPressed: widget.onPressed,
        icon: const Icon(Icons.celebration_rounded, size: 40),
        label: const Text('Start a party', style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800)),
        style: ButtonStyle(
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 40, vertical: 22)),
          side: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.focused) ? const BorderSide(color: Colors.white, width: 5) : null),
        ),
      );
}

/// The page before a phone is connected: what to do, and the four digits.
class _Waiting extends StatelessWidget {
  const _Waiting({required this.name, required this.pin, this.error, this.onLeave, this.update, this.phones, this.call, this.onParty, this.whyNot, this.room, this.onGetSongs, this.news});

  /// Get songs from the internet, and what is new there.
  final VoidCallback? onGetSongs;
  final ({int files, int bytes})? news;

  /// Starts the TV's own party (no phone needed); [whyNot] says why it did not.
  final VoidCallback? onParty;
  final String? whyNot;

  final PlayerDiscovery? phones;
  final Future<String> Function(String host, int port)? call;

  final Widget? update;

  final String name;
  final String pin;
  final String? error;
  final VoidCallback? onLeave;

  /// The room on the TV, for copying songs from a phone.
  final Future<({int free, int total})?> Function()? room;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Container(
      key: const Key('tv-waiting'),
      decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF080A14), Color(0xFF1B1038)])),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          // As large as fits: it is read from across the room, and the code is always seen.
          child: SizedBox.expand(child: FittedBox(
            fit: BoxFit.contain,
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.mic_external_on_rounded, size: 96, color: Colors.white.withValues(alpha: 0.9)),
                  const SizedBox(height: 16),
                  Text('RemoteTunes TV', style: theme.displayMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  Text(name, style: theme.headlineSmall?.copyWith(color: Colors.white70)),
                  if (onParty != null) ...[
                    const SizedBox(height: 32),
                    _StartParty(onPressed: onParty!),
                    const SizedBox(height: 8),
                    Text('Sing on this TV, no phone needed. Guests can pick songs from their phones.', style: theme.titleMedium?.copyWith(color: Colors.white70)),
                    if (whyNot != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(whyNot!, key: const Key('tv-party-why'), style: theme.titleLarge?.copyWith(color: Colors.amberAccent))),
                    const SizedBox(height: 8),
                    const _OnOpen(),
                  ],
                  if (onGetSongs != null) ...[
                    const SizedBox(height: 24),
                    OutlinedButton.icon(
                      key: const Key('tv-get-songs'),
                      onPressed: onGetSongs,
                      icon: const Icon(Icons.cloud_download_rounded, size: 32),
                      label: Text(news == null ? 'Get songs from the internet' : 'New songs are online: ${_newsText(news!)}. Get them', style: const TextStyle(fontSize: 28)),
                      style: ButtonStyle(
                        foregroundColor: const WidgetStatePropertyAll(Colors.white),
                        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 32, vertical: 16)),
                        side: WidgetStateProperty.resolveWith((s) => BorderSide(color: news != null ? Colors.amberAccent : Colors.white54, width: s.contains(WidgetState.focused) ? 5 : 2)),
                      ),
                    ),
                  ],
                  const SizedBox(height: 40),
                  Text('On your phone, open Karaoke, play a song and tap the TV button.', textAlign: TextAlign.center, style: theme.headlineSmall?.copyWith(color: Colors.white)),
                  const SizedBox(height: 24),
                  Text('Ask for the code:', style: theme.titleLarge?.copyWith(color: Colors.white70)),
                  const SizedBox(height: 8),
                  Text(pin, key: const Key('tv-pin'), style: const TextStyle(color: Colors.white, fontSize: 96, fontWeight: FontWeight.w900, letterSpacing: 24)),
                  if (error != null) Padding(padding: const EdgeInsets.only(top: 16), child: Text(error!, key: const Key('tv-error'), style: theme.titleLarge?.copyWith(color: Colors.amberAccent))),
                  if (room != null) _Room(room: room!),
                  if (phones != null && call != null) ...[const SizedBox(height: 32), _Phones(discovery: phones!, call: call!)],
                  if (update != null) ...[const SizedBox(height: 32), update!],
                  // The owner's list, once shown from the party menu's To try.
                  ValueListenableBuilder<bool>(
                    valueListenable: toTryShown,
                    builder: (context, shown, _) => !shown
                        ? const SizedBox.shrink()
                        : Padding(
                            padding: const EdgeInsets.only(top: 32),
                            child: _TvButton(
                              key: const Key('tv-to-try'),
                              icon: Icons.checklist_rounded,
                              label: 'To try',
                              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ToTryScreen(tv: true))),
                            ),
                          ),
                  ),
                  if (onLeave != null) ...[
                    const SizedBox(height: 32),
                    _TvButton(key: const Key('tv-leave'), icon: Icons.arrow_back_rounded, label: 'Back', onPressed: onLeave!),
                  ],
                ],
              ),
            ),
          )),
        ),
      ),
    );
  }
}

/// The buttons on the TV: the player's, the speed and the key. A strong ring shows which one the remote is on.
class _TvBar extends StatelessWidget {
  const _TvBar({required this.display, required this.server, required this.visible, required this.playFocus, required this.onBack, this.onMenu});

  /// The TV's own party: its menu (null: a phone's party).
  final VoidCallback? onMenu;

  final TvDisplay display;
  final TvDisplayServer server;
  final bool visible;
  final FocusNode playFocus;
  final VoidCallback onBack;


  @override
  Widget build(BuildContext context) {
    final speed = (display.tempo * 100).round();
    final key = display.key == 0 ? '0' : (display.key > 0 ? '+${display.key}' : '${display.key}');
    return ExcludeFocus(
      excluding: !visible,
      child: FocusTraversalGroup(
        child: Container(
          key: const Key('tv-bar'),
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 20),
          decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Colors.black87, Colors.transparent])),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _TvButton(key: const Key('tv-previous'), icon: Icons.skip_previous_rounded, label: 'Previous', onPressed: () => server.ask('previous')),
              _TvButton(key: const Key('tv-rewind'), icon: Icons.replay_10_rounded, label: '10 s', onPressed: () => server.skip(-tvSkipSeconds)),
              _TvButton(key: const Key('tv-play'), icon: display.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, label: display.playing ? 'Pause' : 'Play', focusNode: playFocus, onPressed: () => server.togglePlay()),
              _TvButton(key: const Key('tv-forward'), icon: Icons.forward_10_rounded, label: '10 s', onPressed: () => server.skip(tvSkipSeconds)),
              _TvButton(key: const Key('tv-next'), icon: Icons.skip_next_rounded, label: 'Next', onPressed: () => server.ask('next')),
              ...[
              const SizedBox(width: 24),
              _TvButton(key: const Key('tv-slower'), icon: Icons.remove_rounded, label: 'Slower', onPressed: () => server.ask('tempoDown')),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Text('$speed%', key: const Key('tv-speed'), style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w700))),
              _TvButton(key: const Key('tv-faster'), icon: Icons.add_rounded, label: 'Faster', onPressed: () => server.ask('tempoUp')),
              const SizedBox(width: 24),
              _TvButton(key: const Key('tv-key-down'), icon: Icons.arrow_downward_rounded, label: 'Key', onPressed: () => server.ask('keyDown')),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Text('Key $key', key: const Key('tv-key'), style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w700))),
              _TvButton(key: const Key('tv-key-up'), icon: Icons.arrow_upward_rounded, label: 'Key', onPressed: () => server.ask('keyUp')),
              // The guide melody: each press one step louder, 0 to 100 % (only for a song that has one).
              if (display.melody case final level?) ...[
                const SizedBox(width: 24),
                _TvButton(
                  key: const Key('tv-melody'),
                  icon: level > 0 ? Icons.music_note_rounded : Icons.music_off_rounded,
                  label: 'Melody $level%',
                  onPressed: () => server.ask('melody'),
                ),
              ],
              ],
              const SizedBox(width: 24),
              if (onMenu != null)
                _TvButton(key: const Key('tv-party-menu'), icon: Icons.menu_rounded, label: 'Party menu', onPressed: onMenu!)
              else
                _TvButton(key: const Key('tv-stop'), icon: Icons.tv_off_rounded, label: 'Stop', onPressed: onBack),
            ],
          ),
        ),
      ),
    );
  }
}

/// A button for a remote: big, with a thick white ring while it is the one the arrows are on.
class _TvButton extends StatelessWidget {
  const _TvButton({super.key, required this.icon, required this.label, required this.onPressed, this.focusNode});

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Tooltip(
          message: label,
          child: IconButton.filledTonal(
            focusNode: focusNode,
            iconSize: 40,
            onPressed: onPressed,
            icon: Icon(icon),
            style: ButtonStyle(
              minimumSize: const WidgetStatePropertyAll(Size(72, 72)),
              side: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.focused) ? const BorderSide(color: Colors.white, width: 5) : null),
              backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.focused) ? const Color(0xFF6C4DFF) : Colors.white24),
              foregroundColor: const WidgetStatePropertyAll(Colors.white),
            ),
          ),
        ),
      );
}

/// What opening the TV's party is doing (see [_BootScreen]).
enum _Boot { songs, sounds }

/// The loading screen while the TV's party opens, like a karaoke machine booting: the songs are read, then the sounds are got ready.
class _BootScreen extends StatelessWidget {
  const _BootScreen({required this.step, required this.name});

  final _Boot step;
  final String name;

  @override
  Widget build(BuildContext context) {
    Widget line(Key key, String text, {required bool done, required bool now}) => Padding(
          key: key,
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(
              width: 40,
              height: 40,
              child: done
                  ? const Icon(Icons.check_circle_rounded, color: Color(0xFF41D9E3), size: 40)
                  : now
                      ? const Padding(padding: EdgeInsets.all(4), child: CircularProgressIndicator(strokeWidth: 4, color: Color(0xFFFFD43B)))
                      : const Icon(Icons.radio_button_unchecked_rounded, color: Colors.white24, size: 40),
            ),
            const SizedBox(width: 20),
            Text(text, style: TextStyle(fontSize: 36, fontWeight: FontWeight.w700, color: done || now ? Colors.white : Colors.white38)),
          ]),
        );
    return Container(
      key: const Key('tv-boot'),
      decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF080A14), Color(0xFF1B1038)])),
      child: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.mic_external_on_rounded, size: 140, color: Colors.white.withValues(alpha: 0.92)),
          const SizedBox(height: 20),
          const Text('RemoteTunes Karaoke', style: TextStyle(fontSize: 72, fontWeight: FontWeight.w900, color: Colors.white)),
          const SizedBox(height: 8),
          Text(name, style: const TextStyle(fontSize: 30, color: Colors.white60)),
          const SizedBox(height: 56),
          Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            line(const Key('tv-boot-songs'), step == _Boot.songs ? 'Reading the songs…' : 'Songs ready', done: step != _Boot.songs, now: step == _Boot.songs),
            line(const Key('tv-boot-sounds'), step == _Boot.sounds ? 'Loading the sounds…' : 'Sounds', done: false, now: step == _Boot.sounds),
          ]),
          const SizedBox(height: 48),
          const Text('The party starts in a moment', style: TextStyle(fontSize: 28, color: Colors.white54)),
        ]),
      ),
    );
  }
}

/// How loud the guide melody is now, shown a moment after it changed: the percent and a bar.
class _MelodyOsd extends StatelessWidget {
  const _MelodyOsd({required this.level});

  final int level;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: Align(
          alignment: const Alignment(0, -0.75),
          child: Material(
            key: const Key('tv-melody-osd'),
            color: Colors.black87,
            borderRadius: BorderRadius.circular(18),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(28, 18, 28, 22),
              child: SizedBox(
                width: 460,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(level == 0 ? Icons.music_off_rounded : Icons.music_note_rounded, color: Colors.white, size: 36),
                    const SizedBox(width: 12),
                    Text(level == 0 ? 'Melody off' : 'Melody $level%', style: const TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w800)),
                  ]),
                  const SizedBox(height: 14),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(value: level / 100, minHeight: 14, color: const Color(0xFFFFD43B), backgroundColor: Colors.white24),
                  ),
                ]),
              ),
            ),
          ),
        ),
      );
}

/// The key or speed of the song just changed, shown a moment (as [_MelodyOsd], without a bar).
class _TuneOsd extends StatelessWidget {
  const _TuneOsd({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: Align(
          alignment: const Alignment(0, -0.75),
          child: Material(
            key: const Key('tv-tune-osd'),
            color: Colors.black87,
            borderRadius: BorderRadius.circular(18),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(28, 18, 28, 18),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(text.startsWith('Key') ? Icons.tune_rounded : Icons.speed_rounded, color: Colors.white, size: 36),
                const SizedBox(width: 12),
                Text(text, style: const TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w800)),
              ]),
            ),
          ),
        ),
      );
}

/// At the bottom while the sounds (the soundfont) are got ready: a big one takes a slow TV half a minute, and the song waits.
class _SoundsNote extends StatelessWidget {
  const _SoundsNote();

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Material(
            key: const Key('tv-loading-sounds'),
            color: Colors.black87,
            borderRadius: BorderRadius.circular(16),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 28, vertical: 14),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 4)),
                SizedBox(width: 18),
                Text('Loading the sounds… the song starts when they are ready', style: TextStyle(fontSize: 28, color: Colors.white)),
              ]),
            ),
          ),
        ),
      );
}

/// Songs coming from the phone (see tv_copy.dart): how far along, or how it went.
class _CopyBanner extends StatelessWidget {
  const _CopyBanner({required this.copy});
  final Map<String, Object?> copy;

  @override
  Widget build(BuildContext context) {
    final over = copy['over'] == true;
    final done = (copy['done'] as int?) ?? 0, total = (copy['total'] as int?) ?? 0;
    final String text;
    if (over) {
      final ok = copy['ok'] ?? 0, failed = (copy['failed'] as int?) ?? 0;
      text = copy['stopped'] == true
          ? 'Copying stopped: $ok files came. The phone can go on with it later.'
          : failed == 0
              ? 'All songs are on this TV now ($ok files). It can hold a party without the phone.'
              : '$ok files came, $failed did not. Copy again from the phone to get the rest.';
    } else {
      text = 'Copying songs from the phone: ${copy['n']} of ${copy['of']} files, ${sizeText(done)} of ${sizeText(total)}';
    }
    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Material(
          key: const Key('tv-copy'),
          color: Colors.black87,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
            child: SizedBox(
              width: 1100,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 28, color: Colors.white)),
                if (!over) ...[
                  const SizedBox(height: 12),
                  LinearProgressIndicator(value: total == 0 ? null : done / total, minHeight: 10),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Free space on this TV", for whoever copies songs to it from a phone; looked at again now and then (a copy fills it).
class _Room extends StatefulWidget {
  const _Room({required this.room});
  final Future<({int free, int total})?> Function() room;

  @override
  State<_Room> createState() => _RoomState();
}

class _RoomState extends State<_Room> {
  ({int free, int total})? _room;
  Timer? _again;

  @override
  void initState() {
    super.initState();
    unawaited(_look());
    _again = Timer.periodic(const Duration(seconds: 30), (_) => unawaited(_look()));
  }

  Future<void> _look() async {
    final r = await widget.room();
    if (mounted && r != _room) setState(() => _room = r);
  }

  @override
  void dispose() {
    _again?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = _room;
    if (r == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Text(
        'Free space on this TV: ${sizeText(r.free)} of ${sizeText(r.total)}',
        key: const Key('tv-room'),
        style: Theme.of(context).textTheme.titleLarge?.copyWith(color: Colors.white70),
      ),
    );
  }
}
