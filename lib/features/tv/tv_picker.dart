/// The phone's way to a TV: a list of the TVs found on the Wi-Fi (or an address typed), the four digits the first time, and a
/// connected [TvKaraokeEngine]. See docs/26_TV_MODE.md.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../controller/discovery.dart';
import '../karaoke/karaoke_engine.dart' show KaraokeException;
import 'stay_connected.dart';
import 'tv_karaoke_engine.dart';
import 'tv_link.dart';
import 'tv_log.dart';
import 'tv_protocol.dart';

const _knownKey = 'tv_known';

/// The tokens the TVs gave (by the name of the TV), so the four digits are asked only once for each.
Future<Map<String, String>> _known() async {
  try {
    final text = (await SharedPreferences.getInstance()).getString(_knownKey);
    if (text == null) return {};
    return (jsonDecode(text) as Map<String, dynamic>).map((k, v) => MapEntry(k, v as String));
  } catch (_) {
    return {};
  }
}

/// The tokens of the TVs this phone has been let in by, by the name of the TV.
Future<Map<String, String>> knownTvTokens() => _known();

Future<void> _remember(String tv, String token) async {
  final all = await _known();
  all[tv] = token;
  try {
    await (await SharedPreferences.getInstance()).setString(_knownKey, jsonEncode(all));
  } catch (_) {}
}

/// Shows the TVs and connects to the one chosen (see [_choose]); the first time, offers to keep the link when the phone is locked.
Future<TvLink?> connectToTvLink(BuildContext context, {PlayerDiscovery? discovery}) async {
  final link = await _choose(context, discovery);
  if (link != null && context.mounted) unawaited(offerStayConnected(context));
  return link;
}

/// Shows the TVs; gives the connection to the one chosen once the TV let this phone in, or null (nothing chosen, or it said no after saying why).
Future<TvLink?> _choose(BuildContext context, PlayerDiscovery? discovery) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final choice = await showModalBottomSheet<DiscoveredPlayer>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _TvSheet(discovery: discovery ?? BonsoirPlayerDiscovery(type: tvServiceType)),
  );
  TvLog.instance.add(choice == null ? 'the list of TVs was closed without choosing one' : 'chose the TV "${choice.name}" at ${choice.host}', sticky: true);
  if (choice == null || !context.mounted) return null;
  final phone = Platform.localHostname;
  final token = (await _known())[choice.name];
  // It can take some seconds: said, so it does not look as if nothing happened.
  messenger?.showSnackBar(SnackBar(content: Text('Connecting to ${choice.name}…'), duration: const Duration(seconds: 3)));
  try {
    if (token != null) {
      try {
        return await TvLink.connect(choice.host, choice.port, phoneName: phone, token: token);
      } on KaraokeException {
        // The TV forgot this phone (or it was another TV with the same name): the digits are asked.
        if (!context.mounted) return null;
      }
    }
    if (!context.mounted) return null;
    final pin = await _askPin(context, choice.name);
    if (pin == null) return null;
    final link = await TvLink.connect(choice.host, choice.port, phoneName: phone, pin: pin);
    await _remember(choice.name, link.token);
    return link;
  } on KaraokeException catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text(e.message)));
    return null;
  }
}

/// The same, for the karaoke player (the TV makes the karaoke sound).
Future<TvKaraokeEngine?> connectToTv(BuildContext context, {PlayerDiscovery? discovery}) async {
  final link = await connectToTvLink(context, discovery: discovery);
  return link == null ? null : TvKaraokeEngine(link);
}

Future<String?> _askPin(BuildContext context, String tv) => showDialog<String>(
      context: context,
      builder: (_) => _PinDialog(tv: tv),
    );

class _PinDialog extends StatefulWidget {
  const _PinDialog({required this.tv});

  final String tv;

  @override
  State<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<_PinDialog> {
  final _pin = TextEditingController();

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('Code on ${widget.tv}'),
        content: TextField(
          key: const Key('tv-pin-field'),
          controller: _pin,
          autofocus: true,
          keyboardType: TextInputType.number,
          maxLength: 4,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 32, letterSpacing: 12),
          decoration: const InputDecoration(hintText: '0000', helperText: 'The four digits on the TV screen'),
          onSubmitted: (v) => Navigator.pop(context, v.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(key: const Key('tv-pin-ok'), onPressed: () => Navigator.pop(context, _pin.text.trim()), child: const Text('Connect')),
        ],
      );
}

class _TvSheet extends StatefulWidget {
  const _TvSheet({required this.discovery});

  final PlayerDiscovery discovery;

  @override
  State<_TvSheet> createState() => _TvSheetState();
}

class _TvSheetState extends State<_TvSheet> {
  final _address = TextEditingController();

  /// The TVs found, looked for once (written down for Send log as they change).
  late final Stream<List<DiscoveredPlayer>> _found = () {
    var said = '';
    TvLog.instance.add('looking for TVs', sticky: true);
    return widget.discovery.discover().map((tvs) {
      final now = tvs.map((t) => '"${t.name}" at ${t.host}').join(', ');
      if (now != said) TvLog.instance.add('TVs found: ${now.isEmpty ? 'none' : now}', sticky: true);
      said = now;
      return tvs;
    });
  }();
  bool _typing = false;

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  void _useAddress() {
    final text = _address.text.trim();
    if (text.isEmpty) return;
    final parts = text.split(':');
    final port = parts.length > 1 ? int.tryParse(parts[1]) ?? tvPort : tvPort;
    Navigator.pop(context, DiscoveredPlayer(name: text, host: parts[0], port: port));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 8, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Show the words on a TV', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text('Open RemoteTunes on the TV (same Wi-Fi). The sound plays on the TV.', style: theme.textTheme.bodySmall),
          const SizedBox(height: 8),
          StreamBuilder<List<DiscoveredPlayer>>(
            stream: _found,
            initialData: const [],
            builder: (context, snap) {
              final tvs = snap.data ?? const [];
              if (tvs.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Row(children: [SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)), SizedBox(width: 12), Text('Looking for TVs…')]),
                );
              }
              return Column(
                children: [
                  for (final tv in tvs)
                    ListTile(
                      key: ValueKey('tv-${tv.name}'),
                      leading: const Icon(Icons.tv_rounded),
                      title: Text(tv.name),
                      subtitle: Text(tv.host),
                      onTap: () => Navigator.pop(context, tv),
                    ),
                ],
              );
            },
          ),
          if (_typing)
            Row(
              children: [
                Expanded(child: TextField(key: const Key('tv-address'), controller: _address, autofocus: true, keyboardType: TextInputType.url, decoration: const InputDecoration(hintText: '192.168.1.20'), onSubmitted: (_) => _useAddress())),
                IconButton(key: const Key('tv-address-ok'), icon: const Icon(Icons.arrow_forward_rounded), onPressed: _useAddress),
              ],
            )
          else
            TextButton.icon(key: const Key('tv-type'), onPressed: () => setState(() => _typing = true), icon: const Icon(Icons.keyboard_rounded), label: const Text('Type the TV address')),
        ],
      ),
    );
  }
}
