import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/keep_alive.dart';
import '../../core/network_addresses.dart';
import '../player/server/player_library.dart';
import 'bundled_web_player.dart';
import 'computer_server.dart';

/// Switching "play on a computer" on and off. It stays on whatever screen is shown, and with the phone
/// locked, until it is switched off.
class ComputerShare extends ChangeNotifier {
  ComputerShare({this.keepAlive = const KeepAlive(), this.addressesOf = localIpv4Addresses, Future<WebFiles?> Function()? web, this.port = ComputerServer.defaultPort})
      : _web = web ?? BundledWebPlayer.load;

  final KeepAlive keepAlive;
  final Future<List<String>> Function() addressesOf;
  final Future<WebFiles?> Function() _web;
  final int port;

  ComputerServer? _server;
  bool _busy = false;

  bool get busy => _busy;
  bool get isOn => _server != null;

  /// The digits to type on the computer.
  String get code => _server?.code ?? '';

  /// What to type in the computer's browser (more than one when the phone is on several networks).
  List<String> addresses = const [];

  /// Why it could not be switched on.
  String? problem;

  Future<void> start(PlayerLibrary library, String name) async {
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
      final server = ComputerServer(library: library, web: web, name: name, wantedPort: port, onCode: notifyListeners);
      final at = await server.start();
      final found = await addressesOf();
      addresses = [for (final ip in found) 'http://$ip:$at'];
      if (addresses.isEmpty) {
        await server.stop();
        problem = 'This phone is not on a network. Turn Wi-Fi on and try again.';
        return;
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

  Future<void> stop() async {
    final server = _server;
    if (server == null) return;
    _server = null;
    addresses = const [];
    notifyListeners();
    await server.stop();
    await keepAlive.release('computer');
  }

  @override
  void dispose() {
    unawaited(stop());
    super.dispose();
  }
}
