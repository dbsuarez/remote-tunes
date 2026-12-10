/// The phone's door for a TV that wants to be connected ("Connect to my phone" on the TV's waiting page). The phone tells the network it is
/// here (`phoneServiceType`) and answers one question: `POST /tv/connect {name, port}` from a TV. The phone connects to that TV (at the
/// address the question came from) with the token that TV gave it when the four digits were typed, so only a TV the phone has been
/// paired with is answered. See docs/26_TV_MODE.md.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

import '../player/server/player_advertiser.dart';
import '../../core/network_addresses.dart';
import 'tv_protocol.dart';
import 'tv_log.dart';

/// Connects to the TV (host, port, name); returns null when it was done, or a short reason (`unknown`, `busy`, `unreachable`).
typedef TvAsked = Future<String?> Function(String host, int port, String name);

class PhoneDoor {
  PhoneDoor({required this.onAsk, PlayerAdvertiser? advertiser, this.phoneName}) : _advertiser = advertiser ?? BonsoirPlayerAdvertiser(type: phoneServiceType);

  final TvAsked onAsk;
  final PlayerAdvertiser _advertiser;
  final String? phoneName;
  HttpServer? _http;

  int get port => _http?.port ?? 0;

  Future<int> start({int port = 0}) async {
    if (_http != null) return _http!.port;
    final server = await shelf_io.serve(_handle, InternetAddress.anyIPv4, port);
    _http = server;
    try {
      await _advertiser.start(name: phoneName ?? Platform.localHostname, port: server.port, addresses: await localIpv4Addresses());
    } catch (e) {
      logProblem('telling the network this phone is here', e);
      // Not found by name on this network; a TV can still be asked by address.
    }
    return server.port;
  }

  Future<void> stop() async {
    final s = _http;
    _http = null;
    try {
      await _advertiser.stop();
    } catch (_) {}
    await s?.close(force: true);
  }

  Response _json(int status, Map<String, Object?> body) => Response(status, body: jsonEncode(body), headers: {'content-type': 'application/json'});

  Future<Response> _handle(Request request) async {
    if (request.method != 'POST' || request.url.path != 'tv/connect') return Response.notFound('No.');
    final host = (request.context['shelf.io.connection_info'] as HttpConnectionInfo?)?.remoteAddress.address;
    Map<String, dynamic>? body;
    try {
      body = jsonDecode(await request.readAsString()) as Map<String, dynamic>;
    } catch (_) {}
    final name = body?['name'];
    final port = body?['port'];
    if (host == null || name is! String || port is! int) return _json(400, {'ok': false, 'why': 'bad'});
    final why = await onAsk(host, port, name);
    return why == null ? _json(200, {'ok': true}) : _json(why == 'busy' ? 409 : (why == 'unknown' ? 403 : 502), {'ok': false, 'why': why});
  }
}
