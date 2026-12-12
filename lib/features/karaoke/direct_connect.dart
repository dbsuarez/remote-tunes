/// Direct Connect: the phone makes a Wi-Fi network of its own for the guests, so a party needs no router (see DirectSupport.kt).
/// And what an invitation shows: the codes to scan, and the switch.
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'party_server.dart';
import '../../core/widgets/tap_to_copy.dart';

/// The phone's own network: its name, its password, and the phone's address on it.
typedef DirectNetwork = ({String ssid, String pass, String ip});

class DirectConnect extends ChangeNotifier {
  DirectConnect({this.ask = _askAndroid});

  /// A phone has one.
  static DirectConnect instance = DirectConnect();

  static const _channel = MethodChannel('remotetunes/direct');

  /// Asks for what Android wants first ("nearby" or "location").
  final Future<bool> Function(String what) ask;

  static Future<bool> _askAndroid(String what) async => (await (what == 'nearby' ? Permission.nearbyWifiDevices : Permission.locationWhenInUse).request()).isGranted;

  /// Null: off.
  DirectNetwork? get network => _network;
  DirectNetwork? _network;
  bool get busy => _busy;
  bool _busy = false;

  /// Why it could not be turned on (null: no trouble).
  String? get problem => _problem;
  String? _problem;
  int _run = 0;

  Future<void> start() async {
    if (_busy || _network != null) return;
    final run = ++_run;
    _busy = true;
    _problem = null;
    notifyListeners();
    DirectNetwork? made;
    String? problem;
    try {
      made = await _make();
    } on PlatformException catch (e) {
      problem = switch (e.code) {
        'permission' => e.message == 'nearby'
            ? 'Allow RemoteTunes to find nearby devices (Android settings, Apps, RemoteTunes, Permissions).'
            : 'Android needs the Location permission for this. RemoteTunes does not look at where you are.',
        'wifi_off' => 'Turn on Wi-Fi first (it does not have to be connected).',
        'location_off' => 'Turn on Location on this phone first: Android needs it for this.',
        'unsupported' => 'This phone cannot do this. Use its hotspot instead.',
        _ => 'It could not be turned on. Try again, or use the phone\'s hotspot.',
      };
    } catch (_) {
      problem = 'This phone cannot do this. Use its hotspot instead.';
    }
    if (run != _run) return;
    _busy = false;
    _network = made;
    _problem = problem;
    notifyListeners();
  }

  Future<DirectNetwork?> _make() async {
    final random = Random.secure();
    // Digits: easy to type on any phone.
    final pass = [for (var i = 0; i < 8; i++) random.nextInt(10)].join();
    Future<DirectNetwork?> go() async => _read(await _channel.invokeMapMethod<String, String>('start', {'pass': pass}));
    try {
      return await go();
    } on PlatformException catch (e) {
      if (e.code != 'permission' || !await ask(e.message ?? '')) rethrow;
      return go();
    }
  }

  static DirectNetwork? _read(Map<String, String>? m) => m == null ? null : (ssid: m['ssid']!, pass: m['pass']!, ip: m['ip']!);

  Future<void> stop() async {
    _run++;
    if (!_busy && _network == null && _problem == null) return;
    _busy = false;
    _network = null;
    _problem = null;
    notifyListeners();
    try {
      await _channel.invokeMethod<void>('stop');
    } catch (_) {}
  }

  /// Android may have taken it away (Wi-Fi was turned off).
  Future<void> check() async {
    final was = _network;
    if (was == null) return;
    try {
      final now = _read(await _channel.invokeMapMethod<String, String>('state'));
      if (_network != was || now == was) return;
      _network = now;
      notifyListeners();
    } catch (_) {}
  }

  /// What a phone's camera joins the network with.
  static String codeFor(DirectNetwork n) => 'WIFI:T:WPA;S:${n.ssid};P:${n.pass};;';
}

/// The code to scan and the address: of the page, or with Direct Connect first the network and then the page. [server] must be
/// running.
/// Under the QR code, big: the party code, or without one the address itself, to type or read out.
class JoinWord extends StatelessWidget {
  const JoinWord({super.key, required this.server, required this.style});

  final PartyServer server;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    if (server.askCode) return Text(server.room, key: const Key('party-room'), style: style);
    return FutureBuilder<List<String>>(
      future: server.urls(),
      builder: (context, snap) {
        final first = snap.data?.firstOrNull;
        if (first == null) return const SizedBox.shrink();
        return FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(first.replaceFirst(RegExp(r'^https?://'), '').replaceFirst(RegExp(r'/$'), ''), key: const Key('party-room'), style: style?.copyWith(letterSpacing: 1)),
        );
      },
    );
  }
}

class JoinCodes extends StatefulWidget {
  const JoinCodes({super.key, required this.server, this.size = 170});

  final PartyServer server;
  final double size;

  @override
  State<JoinCodes> createState() => _JoinCodesState();
}

class _JoinCodesState extends State<JoinCodes> {
  List<String>? _urls;
  bool _page = false;

  DirectConnect get _direct => DirectConnect.instance;

  @override
  void initState() {
    super.initState();
    _direct.addListener(_look);
    unawaited(_direct.check());
    _look();
  }

  @override
  void dispose() {
    _direct.removeListener(_look);
    super.dispose();
  }

  Future<void> _look() async {
    if (_direct.network == null) _page = false;
    if (mounted) setState(() {});
    final urls = await widget.server.urls();
    if (mounted) setState(() => _urls = urls);
  }

  @override
  Widget build(BuildContext context) {
    final net = _direct.network;
    final faint = DefaultTextStyle.of(context).style.color?.withValues(alpha: 0.6);
    // Tapped, the code copies its link (or, for the Wi-Fi code, the password) to paste in a chat.
    Widget code(String data, {String? copy, String note = 'Link copied'}) => TapToCopy(
          text: copy ?? data,
          note: note,
          child: Container(
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
            padding: const EdgeInsets.all(10),
            child: QrImageView(key: const Key('party-qr'), data: data, size: widget.size, padding: EdgeInsets.zero),
          ),
        );
    if (net == null) {
      final urls = _urls;
      if (urls == null) return SizedBox(height: widget.size);
      if (urls.isEmpty) {
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Text('This phone is not on a Wi-Fi network, so guests cannot reach it. Join one, or turn on Direct Connect.', key: Key('party-no-network'), textAlign: TextAlign.center),
        );
      }
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          code(urls.first),
          const SizedBox(height: 6),
          const Text('Scan to join and pick your songs. Guests must be on the same Wi-Fi.', textAlign: TextAlign.center),
          for (final u in urls) SelectableText(u, key: const Key('party-url'), style: TextStyle(fontSize: 11, color: faint)),
        ],
      );
    }
    final url = 'http://${net.ip}:${widget.server.port}${widget.server.joinPath}';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SegmentedButton<bool>(
          key: const Key('direct-step'),
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: false, label: Text('1. Wi-Fi', key: Key('direct-step-wifi'))),
            ButtonSegment(value: true, label: Text('2. Songs', key: Key('direct-step-page'))),
          ],
          selected: {_page},
          onSelectionChanged: (v) => setState(() => _page = v.first),
        ),
        const SizedBox(height: 8),
        _page ? code(url) : code(DirectConnect.codeFor(net), copy: net.pass, note: 'Password copied'),
        const SizedBox(height: 6),
        if (_page) ...[
          const Text('Then scan this to pick your songs.', textAlign: TextAlign.center),
          SelectableText(url, key: const Key('party-url'), style: TextStyle(fontSize: 11, color: faint)),
        ] else ...[
          const Text('Scan this first, and stay connected even if your phone says there is no internet.', textAlign: TextAlign.center),
          SelectableText('${net.ssid}\nPassword: ${net.pass}', key: const Key('direct-network'), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
        ],
      ],
    );
  }
}

/// The switch as a button, for a place with no room for the whole row.
class DirectConnectButton extends StatelessWidget {
  const DirectConnectButton({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: DirectConnect.instance,
        builder: (context, _) {
          final d = DirectConnect.instance;
          final on = d.network != null;
          return IconButton(
            key: const Key('direct-button'),
            tooltip: on ? 'Turn off Direct Connect' : 'Direct Connect: guests join this phone',
            icon: d.busy
                ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : Icon(Icons.wifi_tethering_rounded, color: on ? Theme.of(context).colorScheme.primary : Colors.white54),
            onPressed: d.busy ? null : (on ? d.stop : d.start),
          );
        },
      );
}

/// The switch.
class DirectConnectTile extends StatelessWidget {
  const DirectConnectTile({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: DirectConnect.instance,
        builder: (context, _) {
          final d = DirectConnect.instance;
          return SwitchListTile(
            key: const Key('direct-switch'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Direct Connect'),
            subtitle: Text(
              d.problem ?? (d.busy ? 'Getting ready…' : (d.network != null ? 'On: guests join this phone\'s own Wi-Fi.' : 'For a place with no Wi-Fi: guests join this phone.')),
              style: d.problem == null ? null : const TextStyle(color: Color(0xFFFFC107)),
            ),
            value: d.busy || d.network != null,
            onChanged: d.busy ? null : (v) => v ? d.start() : d.stop(),
          );
        },
      );
}
