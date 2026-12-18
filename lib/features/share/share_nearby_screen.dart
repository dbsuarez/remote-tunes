/// Share songs and extras (Karaoke ⋮): this phone hands out its RemoteTunes songs and extras to a phone nearby, which scans the
/// QR shown here (see get_nearby_screen.dart). The copy server of the TV copy, with its key, runs only while this is open.
library;

import 'dart:async';

import 'package:flutter/material.dart' hide KeepAlive;
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/keep_alive.dart';
import '../../core/network_addresses.dart';
import '../../core/screen_awake.dart';
import '../tv/tv_copy.dart' show TvCopyServer, remoteTunesRoot, sizeText;
import 'share_files.dart';
import 'share_qr.dart';

/// A running share: its port and key, and how to stop it.
typedef ShareServing = ({int port, String key, Future<void> Function() stop});

/// Starts the copy server for [paths] (by number) and its [list] (a test gives its own).
Future<ShareServing> serveShare(List<String> paths, Map<String, Object?> Function() list) async {
  final server = TvCopyServer(paths, list: list);
  final port = await server.start();
  return (port: port, key: server.key, stop: server.stop);
}

class ShareNearbyScreen extends StatefulWidget {
  const ShareNearbyScreen({super.key, this.root = remoteTunesRoot, this.name, this.addresses = localIpv4Addresses, this.keepAlive = const KeepAlive(), this.serve = serveShare});

  final Future<ShareServing> Function(List<String> paths, Map<String, Object?> Function() list) serve;

  final String root;

  /// What the other phone calls this one.
  final String? name;
  final Future<List<String>> Function() addresses;
  final KeepAlive keepAlive;

  @override
  State<ShareNearbyScreen> createState() => _ShareNearbyScreenState();
}

class _ShareNearbyScreenState extends State<ShareNearbyScreen> {
  ShareServing? _server;
  ShareQr? _qr;
  bool _ready = false;
  final _closed = Completer<void>();
  Map<String, ({int files, int bytes})> _kinds = const {};

  @override
  void initState() {
    super.initState();
    unawaited(ScreenAwake.during(() => _closed.future));
    unawaited(widget.keepAlive.hold('share-nearby', 'Sharing songs and extras'));
    _start();
  }

  Future<void> _start() async {
    final files = shareFilesUnder(widget.root).values.toList()..sort((a, b) => a.rel.compareTo(b.rel));
    final kinds = missingByKind(files, const {});
    final addresses = await widget.addresses();
    if (!mounted || _closed.isCompleted) return;
    if (addresses.isNotEmpty) {
      final name = widget.name ?? 'A phone';
      final list = {
        'name': name,
        'files': [for (var i = 0; i < files.length; i++) [i, files[i].rel, files[i].size, files[i].modified]],
      };
      final server = await widget.serve([for (final f in files) '${widget.root}/${f.rel}'], () => list);
      if (!mounted || _closed.isCompleted) {
        await server.stop();
        return;
      }
      _server = server;
      _qr = ShareQr(base: 'http://${addresses.first}:${server.port}', key: server.key, name: name);
    }
    setState(() {
      _kinds = kinds;
      _ready = true;
    });
  }

  @override
  void dispose() {
    if (!_closed.isCompleted) _closed.complete();
    unawaited(_server?.stop());
    unawaited(widget.keepAlive.release('share-nearby'));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final qr = _qr;
    return Scaffold(
      appBar: AppBar(title: const Text('Share songs and extras')),
      body: !_ready
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(20), children: [
              if (qr == null)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 40),
                  child: Text('Connect to Wi-Fi (or turn on the hotspot) to share. The other phone must be on the same Wi-Fi, or on this phone\'s hotspot.', textAlign: TextAlign.center),
                )
              else ...[
                const Text('On the other phone: Karaoke ⋮ > Get songs and extras > Scan the QR.', textAlign: TextAlign.center),
                const SizedBox(height: 16),
                Center(
                  child: Container(
                    key: const Key('share-qr'),
                    color: Colors.white,
                    padding: const EdgeInsets.all(12),
                    child: QrImageView(key: ValueKey<String>(qr.encode()), data: qr.encode(), size: 240, padding: EdgeInsets.zero),
                  ),
                ),
                const SizedBox(height: 8),
                Text(qr.base.replaceFirst('http://', ''), key: const Key('share-address'), textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
                const SizedBox(height: 8),
                const Text('Both phones on the same Wi-Fi (or the other on this phone\'s hotspot). Keep this screen open while the other phone copies.', textAlign: TextAlign.center),
              ],
              const SizedBox(height: 20),
              Text('What is shared', style: theme.textTheme.titleMedium),
              if (_kinds.isEmpty) const Padding(padding: EdgeInsets.only(top: 8), child: Text('Nothing yet: this phone has no songs or extras in RemoteTunes.')),
              for (final e in _kinds.entries)
                ListTile(
                  key: Key('share-kind-${e.key}'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(shareKinds[e.key]!),
                  trailing: Text('${e.value.files} ${e.value.files == 1 ? 'file' : 'files'}, ${sizeText(e.value.bytes)}'),
                ),
            ]),
    );
  }
}
