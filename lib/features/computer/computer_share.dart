import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:web_socket_channel/web_socket_channel.dart';

import '../../core/protocol/protocol.dart';
import '../../core/keep_alive.dart';
import '../../core/network_addresses.dart';
import '../player/playback_engine.dart';
import '../player/queue_aware_engine.dart';
import '../player/server/player_library.dart';
import '../player/server/player_server.dart';
import '../player/server/server_channel.dart';
import '../player/sleep_timer.dart';
import '../tv/tv_cast_controller.dart';
import '../tv/tv_protocol.dart';
import 'bundled_web_player.dart';
import 'computer_server.dart';
import 'computer_speaker.dart';

/// Switching "play on a computer" on and off. It stays on whatever screen is shown, and with the phone
/// locked, until it is switched off.
class ComputerShare extends ChangeNotifier {
  ComputerShare({this.keepAlive = const KeepAlive(), this.addressesOf = localIpv4Addresses, Future<WebFiles?> Function()? web, this.port = ComputerServer.defaultPort, this.cloudReady, this.cloud})
      : _web = web ?? BundledWebPlayer.load;

  final KeepAlive keepAlive;

  /// The phone's Cloud Library, for the page to play (see [ComputerServer.cloud]).
  final Future<bool> Function()? cloudReady;
  final Future<Map<String, Object?>?> Function()? cloud;
  final Future<List<String>> Function() addressesOf;
  final Future<WebFiles?> Function() _web;
  final int port;

  ComputerServer? _server;
  bool _busy = false;

  /// Answers a computer that follows this phone: the same control as a second phone has.
  PlayerServer? _control;
  TvCastController? _cast;
  QueueAwareEngine? _engine;
  PlayerLibrary? _library;

  /// A computer is playing this phone's music right now.
  bool get following => _cast != null;

  bool get busy => _busy;
  bool get isOn => _server != null;

  /// The digits to type on the computer.
  String get code => _server?.code ?? '';

  /// What to type in the computer's browser (more than one when the phone is on several networks).
  List<String> addresses = const [];

  /// Why it could not be switched on.
  String? problem;

  /// With [engine] given, a computer can also follow this phone: play what it plays and control it.
  Future<void> start(PlayerLibrary library, String name, {QueueAwareEngine? engine, SleepTimerService? sleepTimer}) async {
    if (_busy || isOn) return;
    _busy = true;
    problem = null;
    notifyListeners();
    try {
      final web = await _web();
      if (web == null) {
        problem = 'This copy of the app was built without the web player.';
        return;
      }
      _library = library;
      _engine = engine;
      final server = ComputerServer(
        library: library,
        web: web,
        name: name,
        wantedPort: port,
        onCode: notifyListeners,
        onControl: engine == null ? null : (channel) => _control?.acceptConnection(WebSocketServerChannel(channel, 'computer')),
        onSpeaker: engine == null ? null : _speaker,
        cloudReady: cloudReady,
        cloud: cloud,
      );
      final at = await server.start();
      final found = await addressesOf();
      addresses = [for (final ip in found) 'http://$ip:$at'];
      if (addresses.isEmpty) {
        await server.stop();
        problem = 'This phone is not on a network. Turn Wi-Fi on and try again.';
        return;
      }
      if (engine != null) {
        final control = PlayerServer(
          engine: engine,
          deviceName: name,
          library: library,
          enableLocal: false,
          trustConnections: true,
          sleepTimer: sleepTimer,
          // A hidden browser tab may only get to say it is there once a minute.
          staleTimeout: const Duration(minutes: 3),
        );
        await control.start();
        _control = control;
      }
      _server = server;
      await keepAlive.hold('computer', 'Playing your music on a computer');
    } catch (_) {
      problem = 'It could not be started on this phone.';
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// For a connected remote that wants the sound on its own computer: where to go and the digits. [start]
  /// switches it on when it is off and [mayStart].
  Future<Map<String, Object?>> link({required Future<void> Function() start, required bool mayStart}) async {
    if (!isOn) {
      if (!mayStart) {
        throw PlaybackException(ErrorCodes.permissionDenied, 'On the phone, open "Play on a computer" and press Start.');
      }
      await start();
      if (!isOn) throw PlaybackException(ErrorCodes.playbackFailed, problem ?? 'It could not be started on the phone.');
    }
    return {'addresses': addresses, 'code': code};
  }

  /// A computer is the speaker now (the one before, if any, is let go).
  Future<void> _speaker(WebSocketChannel channel) async {
    final engine = _engine;
    final library = _library;
    final link = SpeakerLink(channel);
    if (engine == null || library == null || _server == null) {
      await link.release();
      return;
    }
    final old = _cast;
    final cast = TvCastController(engine: engine, server: const ComputerSongs(), link: link, library: library, pauseAtEnd: true);
    _cast = cast;
    // The old one first, or it would give this phone its sound back after the new one silenced it. It does
    // not pause: the music goes on, on the new computer.
    if (old != null) await old.stop(pause: false);
    if (_cast != cast) return;
    await cast.start();
    notifyListeners();
    unawaited(link.lost.then((_) async {
      await cast.stop();
      if (_cast == cast) {
        _cast = null;
        notifyListeners();
      }
    }));
  }

  /// The phone was chosen as the place to play: the music goes on here, and the computer is told so it
  /// does not take it again. It stays connected as a remote.
  Future<void> takeBack() async {
    final cast = _cast;
    if (cast == null) return;
    _cast = null;
    notifyListeners();
    cast.link.send(TvTo.castStop, {'takenBack': true});
    await cast.stop(pause: false);
  }

  Future<void> stop() async {
    final server = _server;
    if (server == null) return;
    _server = null;
    addresses = const [];
    final cast = _cast;
    final control = _control;
    _cast = null;
    _control = null;
    notifyListeners();
    await cast?.stop();
    await control?.stop();
    await server.stop();
    await keepAlive.release('computer');
  }

  @override
  void dispose() {
    unawaited(stop());
    super.dispose();
  }
}
