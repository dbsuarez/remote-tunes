/// Some phones stop an app soon after the screen is locked, whatever it is doing, and the TV then loses the phone. Android has a
/// switch against that: this asks for it, once, when a TV is first connected, and shows it in Settings.
library;

import 'package:flutter/material.dart' hide KeepAlive;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/keep_alive.dart';

const _askedKey = 'tv_stay_asked';

/// Asks once whether the app may go on running with the phone locked.
Future<void> offerStayConnected(BuildContext context, {KeepAlive keepAlive = const KeepAlive()}) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_askedKey) ?? false) return;
    if (await keepAlive.unrestricted() || !context.mounted) return;
    await prefs.setBool(_askedKey, true);
    if (!context.mounted) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Keep the TV when this phone is locked?'),
        content: const Text('Phones often stop an app soon after they are locked, and the TV then loses the connection. Android will ask '
            'if RemoteTunes may run in the background: choose Allow.\n\nYou can change it later in Settings > Keep running when locked.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Not now')),
          FilledButton(key: const Key('stay-allow'), onPressed: () => Navigator.pop(c, true), child: const Text('Continue')),
        ],
      ),
    );
    if (yes == true) await keepAlive.askUnrestricted();
  } catch (_) {
    // It is only an offer.
  }
}

class StayConnectedTile extends StatefulWidget {
  const StayConnectedTile({super.key, this.keepAlive = const KeepAlive()});

  final KeepAlive keepAlive;

  @override
  State<StayConnectedTile> createState() => _StayConnectedTileState();
}

class _StayConnectedTileState extends State<StayConnectedTile> with WidgetsBindingObserver {
  bool _allowed = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final ok = await widget.keepAlive.unrestricted();
    if (mounted) setState(() => _allowed = ok);
  }

  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(_allowed ? Icons.lock_open_rounded : Icons.lock_clock_rounded),
        title: const Text('Keep running when locked'),
        subtitle: Text(_allowed
            ? 'Allowed: Android does not stop the app to save battery while a TV is connected.'
            : 'Not allowed: a TV can lose this phone soon after it is locked. Tap, then choose Allow.'),
        trailing: _allowed ? const Icon(Icons.check_circle_rounded) : const Icon(Icons.open_in_new_rounded),
        onTap: _allowed ? null : widget.keepAlive.askUnrestricted,
      );
}
