/// The invitation shown to the host: a QR code to scan, the room code and the address, and how many guests have joined.
library;

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'party_server.dart';

class PartyInviteSheet extends StatefulWidget {
  const PartyInviteSheet({super.key, required this.server, this.port = 8080});

  final PartyServer server;

  /// The port wanted first (a test asks for any).
  final int port;

  @override
  State<PartyInviteSheet> createState() => _PartyInviteSheetState();
}

class _PartyInviteSheetState extends State<PartyInviteSheet> {
  late final Future<List<String>> _urls = () async {
    await widget.server.start(wanted: widget.port);
    return widget.server.urls();
  }();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: FutureBuilder<List<String>>(
          future: _urls,
          builder: (context, snap) {
            if (snap.hasError) return const Text('The party could not start.', key: Key('party-error'));
            if (!snap.hasData) return const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()));
            final urls = snap.data!;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Join the karaoke', style: theme.textTheme.titleLarge),
                const SizedBox(height: 4),
                const Text('Scan to join and pick your songs. Everyone needs to be on the same Wi-Fi.', textAlign: TextAlign.center),
                const SizedBox(height: 16),
                if (urls.isEmpty)
                  const Text('This phone is not on a Wi-Fi network, so guests cannot reach it.', key: Key('party-no-network'))
                else
                  Container(
                    color: Colors.white,
                    padding: const EdgeInsets.all(12),
                    child: QrImageView(key: const Key('party-qr'), data: urls.first, size: 220),
                  ),
                const SizedBox(height: 12),
                Text(widget.server.room, key: const Key('party-room'), style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: 4, color: theme.colorScheme.primary)),
                for (final u in urls) SelectableText(u, key: const Key('party-url'), style: theme.textTheme.bodySmall),
                const SizedBox(height: 8),
                ValueListenableBuilder<int>(
                  valueListenable: widget.server.guestCount,
                  builder: (_, n, __) => Text(n == 0 ? 'Nobody has joined yet' : '$n joined', key: const Key('party-count'), style: theme.textTheme.titleMedium),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  key: const Key('party-stop'),
                  onPressed: () async {
                    await widget.server.stop();
                    if (context.mounted) Navigator.pop(context);
                  },
                  child: const Text('Stop inviting'),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}


/// The link to the host's page: the QR code to scan with a second phone, which then runs the party (pause, skip, queue, songs).
class PartyHostLinkSheet extends StatefulWidget {
  const PartyHostLinkSheet({super.key, required this.server, this.port = 8080});

  final PartyServer server;
  final int port;

  @override
  State<PartyHostLinkSheet> createState() => _PartyHostLinkSheetState();
}

class _PartyHostLinkSheetState extends State<PartyHostLinkSheet> {
  late final Future<List<String>> _urls = () async {
    await widget.server.start(wanted: widget.port);
    return widget.server.hostUrls();
  }();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: FutureBuilder<List<String>>(
          future: _urls,
          builder: (context, snap) {
            if (snap.hasError) return const Text('The party could not start.', key: Key('host-link-error'));
            if (!snap.hasData) return const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()));
            final urls = snap.data!;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Host remote', style: theme.textTheme.titleLarge),
                const SizedBox(height: 4),
                const Text('Scan with your own second phone to run the party from it: pause, skip, the queue and adding songs. Keep this code to yourself: anyone who has it controls the party.', textAlign: TextAlign.center),
                const SizedBox(height: 16),
                if (urls.isEmpty)
                  const Text('This phone is not on a Wi-Fi network.', key: Key('host-link-no-network'))
                else
                  Container(
                    color: Colors.white,
                    padding: const EdgeInsets.all(12),
                    child: QrImageView(key: const Key('host-link-qr'), data: urls.first, size: 220),
                  ),
                const SizedBox(height: 8),
                for (final u in urls) SelectableText(u, key: const Key('host-link-url'), style: theme.textTheme.bodySmall),
              ],
            );
          },
        ),
      ),
    );
  }
}
