/// Sending the music to a TV: the sound plays there, this phone's speaker is silent and its buttons go on
/// working. Kept apart from Now Playing's buttons, so it goes on when they are not on screen.
library;

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../music/cast_control.dart';
import '../player/queue_aware_engine.dart';
import '../player/server/player_library.dart';
import '../karaoke/karaoke_prefs.dart' show tvBgvSettings, tvLook;
import '../karaoke/karaoke_shelf.dart';
import '../karaoke/stage_backdrop.dart' show StageBackdrop;
import '../karaoke/song_pack.dart' show readSongBytes;
import 'cast_file_server.dart';
import 'tv_karaoke_engine.dart';
import 'tv_karaoke_host.dart';
import 'tv_cast_controller.dart';
import 'tv_catalogue.dart';
import 'tv_copy_screen.dart';
import 'tv_link.dart';
import 'tv_logs_collect.dart';
import 'phone_door.dart';
import 'tv_picker.dart';
import 'tv_log.dart';

class MusicCast extends ChangeNotifier implements CastControl {
  MusicCast({required this.engine, required this.library, this.connect = connectToTvLink, this.skin});

  final QueueAwareEngine engine;
  final PlayerLibrary library;

  /// The colours the owner chose, to tell the TV (see `skinToTv`).
  final Map<String, Object?> Function()? skin;
  BuildContext? _screen;

  /// Finds a TV and connects (a test passes its own).
  final Future<TvLink?> Function(BuildContext context) connect;

  TvCastController? _cast;
  bool _gone = false;

  @override
  String? get tv => _cast?.tv;

  /// The line to the TV the music is linked to (null: none, or it is gone).
  TvLink? get link {
    final l = _cast?.link;
    return l is TvLink && !l.isLost ? l : null;
  }

  /// Sends a Tube-oke list to the TV that is linked (false: there is none).
  Future<bool> sendYt(String name, List<String> ids) async {
    final cast = _cast;
    if (cast == null || ids.isEmpty) return false;
    await cast.playYt(name, ids);
    return true;
  }

  /// The TV the music is linked to, for the karaoke screens to sing on (null: there is none, or it is lent already). When they let it
  /// go, the TV shows its home screen again and stays linked.
  TvKaraokeEngine? karaokeEngine() {
    final cast = _cast;
    final link = cast?.link;
    if (cast == null || link is! TvLink || link.isLost || cast.isLent) return null;
    cast.lend();
    return TvKaraokeEngine(link, onRelease: cast.takeBack);
  }

  @override
  Future<void> toggle(BuildContext context) async {
    final running = _cast;
    if (running != null) {
      _cast = null;
      notifyListeners();
      await running.stop();
      return;
    }
    // Taken now: the button that was pressed may be gone by the time the TV is.
    final messenger = ScaffoldMessenger.maybeOf(context);
    _screen = context;
    final link = await connect(context);
    if (link == null || _gone) return;
    await _begin(link, messenger);
  }

  /// Starts the music cast on a connected [link].
  Future<void> _begin(TvLink link, ScaffoldMessengerState? messenger) async {
    final server = CastFileServer(library);
    // The TV's Karaoke tab takes the owner's setting for another machine's numbers (Reyna), the same one the party uses.
    final machine = (await SharedPreferences.getInstance()).getBool('party_machineNumbers') ?? false;
    late final TvCastController cast;
    cast = TvCastController(
      engine: engine,
      server: server,
      link: link,
      library: library,
      skin: skin,
      catalogue: TvCatalogue(library: library, engine: engine, server: server, link: link),
      onTyping: () => _type(cast),
      karaoke: TvKaraokeHost(link: link, songs: KaraokeShelf.songs, readBytes: readSongBytes, pauseMusic: engine.pause, videos: () => StageBackdrop.onlyChosen(StageBackdrop.bgvVideos()), bgvAt: server.bgvAt, bgvSettings: tvBgvSettings, look: tvLook, machine: machine),
    );
    _cast = cast;
    notifyListeners();
    await cast.start();
    // Songs new on this phone since the last copy to this TV.
    unawaited(checkNewSongs(link, messenger: messenger, open: (l) {
      final screen = _screen;
      if (screen != null && screen.mounted) Navigator.of(screen).push(MaterialPageRoute<void>(builder: (_) => TvCopyScreen(link: l)));
    }).catchError((Object _) => ''));
    // Logs the TV saved when something went wrong there.
    unawaited(collectTvLogs(link, messenger: messenger, read: (folder) {
      final screen = _screen;
      if (screen != null && screen.mounted) Navigator.of(screen).push(MaterialPageRoute<void>(builder: (_) => TvLogsScreen(folder: folder, tv: link.tv)));
    }).catchError((Object _) => 0));
    unawaited(cast.link.lost.then((_) {
      if (_gone || _cast != cast) return;
      messenger?.showSnackBar(const SnackBar(content: Text('The TV is not there any more. The music plays on this phone.')));
      _cast = null;
      notifyListeners();
    }));
  }

  PhoneDoor? _door;

  /// Lets a TV that this phone knows ask to be connected (its "Connect to my phone"): it works while the app is awake.
  Future<void> openDoor() async {
    if (_door != null || _gone) return;
    final door = PhoneDoor(onAsk: _tvAsked);
    _door = door;
    await door.start();
  }

  /// A TV asked to be connected. Returns why not, or null when it was done.
  Future<String?> _tvAsked(String host, int port, String name) async {
    if (_cast != null) return 'busy';
    final token = (await knownTvTokens())[name];
    if (token == null) return 'unknown';
    try {
      final link = await TvLink.connect(host, port, phoneName: Platform.localHostname, token: token);
      if (_gone || _cast != null) {
        await link.release();
        return 'busy';
      }
      await _begin(link, null);
      return null;
    } catch (e) {
      logProblem('connecting to the TV that asked', e);
      return 'unreachable';
    }
  }

  /// The TV is searching and asks for this phone's keyboard: a box whose words go to the TV's search box as they are typed.
  void _type(TvCastController cast) {
    final screen = _screen;
    if (screen == null || !screen.mounted) return;
    unawaited(showDialog<void>(
      context: screen,
      builder: (_) => AlertDialog(
        title: Text('Type for ${cast.tv}'),
        content: TextField(key: const Key('tv-type'), autofocus: true, onChanged: cast.typed, textInputAction: TextInputAction.search, decoration: const InputDecoration(hintText: 'What to look for')),
        actions: [TextButton(onPressed: () => Navigator.of(screen, rootNavigator: true).pop(), child: const Text('Done'))],
      ),
    ));
  }

  @override
  void dispose() {
    _gone = true;
    unawaited(_door?.stop());
    _door = null;
    final running = _cast;
    _cast = null;
    if (running != null) unawaited(running.stop());
    super.dispose();
  }
}
