/// The studio when this page was served by a phone: the phone's own songs, playing in this browser.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/cloud/cloud_models.dart';
import '../web_skin.dart';
import 'browser_audio.dart';
import 'cloud_session.dart';
import 'phone_api.dart';
import 'studio_shell.dart';

/// The phone that served the page (null: the page is the one on the internet). Set in `main_web.dart`.
final webPhoneProvider = Provider<PhoneApi?>((ref) => null);

class PhoneStudio extends StatefulWidget {
  const PhoneStudio({super.key, required this.api, this.audio});

  final PhoneApi api;

  /// What makes the sound (a test passes a fake).
  final BrowserAudio Function()? audio;

  @override
  State<PhoneStudio> createState() => _PhoneStudioState();
}

class _PhoneStudioState extends State<PhoneStudio> {
  final _code = TextEditingController();
  CloudPlayer? _player;
  String _name = 'your phone';
  String? _message;
  bool _busy = true;

  /// Counts the readings of the library, so the studio reads its lists again.
  int _reading = 0;

  /// The last problem said about a song, so it is said once.
  String? _said;

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void dispose() {
    _code.dispose();
    _player?.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    setState(() => _busy = true);
    final hello = await widget.api.hello(timeout: PhoneApi.wait);
    if (!mounted) return;
    if (hello == null) {
      setState(() {
        _busy = false;
        _message = PhoneApi.unreachable;
      });
      return;
    }
    _name = hello.name;
    if (hello.paired) {
      await _load();
    } else {
      setState(() {
        _busy = false;
        _drop();
      });
    }
  }

  void _drop() {
    _player?.removeListener(_problems);
    _player?.dispose();
    _player = null;
  }

  Future<void> _load() async {
    setState(() => _busy = true);
    try {
      final catalog = await widget.api.library();
      if (!mounted) return;
      if (catalog == null) {
        _drop();
      } else if (_player case final player?) {
        player.updateCatalog(catalog);
        _reading++;
      } else {
        _player = CloudPlayer(
          config: CloudConfig(publicUrl: widget.api.base),
          catalog: catalog,
          audio: widget.audio?.call(),
          lyricsFor: (song) => widget.api.lyrics(song.id),
        )..addListener(_problems);
      }
      _message = null;
    } catch (_) {
      _message = PhoneApi.unreachable;
    }
    if (mounted) setState(() => _busy = false);
  }

  void _problems() {
    final problem = _player?.problem;
    if (problem == _said) return;
    _said = problem;
    if (problem != null && mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('$problem ${PhoneApi.unreachable}')));
  }

  Future<void> _pair() async {
    final code = _code.text.trim();
    if (code.length != 6 || _busy) return;
    setState(() => _busy = true);
    final refused = await widget.api.pair(code);
    if (!mounted) return;
    if (refused != null) {
      setState(() {
        _busy = false;
        _message = refused;
      });
      return;
    }
    _code.clear();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final player = _player;
    if (player != null) {
      return ListenableBuilder(
        listenable: player,
        builder: (context, _) => StudioShell(
          key: ValueKey('phone-studio-$_reading'),
          session: player,
          brand: 'RemoteTunes · $_name',
          actions: [
            const WebSkinButton(),
            IconButton(key: const Key('phone-refresh'), tooltip: 'Read the songs again', icon: const Icon(Icons.refresh_rounded), onPressed: _busy ? null : _load),
          ],
        ),
      );
    }
    final theme = Theme.of(context);
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.phone_android_rounded, size: 56),
                const SizedBox(height: 16),
                Text('Play the songs of $_name here', textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
                const SizedBox(height: 8),
                const Text('Type the six digits shown on the phone.', textAlign: TextAlign.center),
                const SizedBox(height: 20),
                TextField(
                  key: const Key('phone-code'),
                  controller: _code,
                  autofocus: true,
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  style: theme.textTheme.headlineMedium?.copyWith(letterSpacing: 8),
                  decoration: const InputDecoration(counterText: ''),
                  onSubmitted: (_) => _pair(),
                ),
                const SizedBox(height: 16),
                if (_busy)
                  const CircularProgressIndicator()
                else
                  Wrap(
                    spacing: 12,
                    children: [
                      FilledButton(key: const Key('phone-connect'), onPressed: _pair, child: const Text('Connect')),
                      if (_message == PhoneApi.unreachable) OutlinedButton(onPressed: _open, child: const Text('Try again')),
                    ],
                  ),
                if (_message != null) ...[
                  const SizedBox(height: 16),
                  Text(_message!, key: const Key('phone-message'), textAlign: TextAlign.center, style: TextStyle(color: theme.colorScheme.error)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
