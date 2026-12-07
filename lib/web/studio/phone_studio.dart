/// The studio when this page was served by a phone. Two ways, with a switch: follow the phone (this
/// browser is its speaker and a remote for it) or play the phone's songs on its own.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../core/computer_hop.dart';
import '../../features/cloud/cloud_models.dart';
import '../../features/controller/controller_client.dart';
import '../../features/controller/remote_session.dart';
import '../web_skin.dart';
import 'browser_audio.dart';
import 'cloud_session.dart';
import 'phone_api.dart';
import 'phone_follow.dart';
import 'studio_shell.dart';

/// The phone that served the page (null: the page is the one on the internet). Set in `main_web.dart`.
final webPhoneProvider = Provider<PhoneApi?>((ref) => null);

/// The digits and the way back, when the page was jumped to from the one on the internet.
final webHopProvider = Provider<ComputerHop?>((ref) => null);

/// Leaves this page for another address, in the same tab (null: not in a browser).
final webGoToProvider = Provider<void Function(String url)?>((ref) => null);

class PhoneStudio extends StatefulWidget {
  const PhoneStudio({super.key, required this.api, this.audio, this.socket, this.initialFollow = true, this.onFollow, this.hopCode, this.back, this.goTo});

  final PhoneApi api;

  /// Opens the web sockets (a test passes its own).
  final SocketOpener? socket;
  final bool initialFollow;

  /// The digits that came with a jump from the internet page: typed for the person, who then follows.
  final String? hopCode;

  /// Where that page is, and how to go there.
  final String? back;
  final void Function(String url)? goTo;

  /// The switch was moved (to remember it).
  final ValueChanged<bool>? onFollow;

  /// What makes the sound (a test passes a fake).
  final BrowserAudio Function()? audio;

  @override
  State<PhoneStudio> createState() => _PhoneStudioState();
}

class _PhoneStudioState extends State<PhoneStudio> {
  final _code = TextEditingController();
  CloudPlayer? _player;
  FollowPhone? _followed;
  late bool _follow = widget.initialFollow;

  /// Paired from before: one press is still needed, as browsers play nothing on a page nobody touched.
  bool _waiting = false;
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
    _drop();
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
    var paired = hello.paired;
    String? refused;
    if (widget.hopCode case final code? when !_hopped) {
      _hopped = true;
      if (!paired) {
        refused = await widget.api.pair(code);
        if (!mounted) return;
        paired = refused == null;
      }
      if (paired) _follow = true;
    }
    setState(() {
      _busy = false;
      _message = refused;
      _drop();
      _waiting = paired;
    });
  }

  bool _hopped = false;

  /// Back to the page on the internet; a phone being followed takes the music with it.
  Future<void> _goBack() async {
    await _followed?.handBack();
    widget.goTo?.call(widget.back!);
  }

  List<Widget> _backButton(String label) => [
        if (widget.back != null && widget.goTo != null)
          TopBarButton(key: const Key('phone-back'), icon: Icons.phone_android_rounded, label: label, tooltip: label, onPressed: _goBack),
      ];

  /// Paired: the chosen way is started.
  Future<void> _enter() async {
    setState(() {
      _drop();
      _waiting = false;
      _message = null;
    });
    if (!_follow) return _load();
    final followed = FollowPhone(
      api: widget.api,
      audio: widget.audio?.call() ?? JustAudioBrowser(),
      socket: widget.socket ?? WebSocketChannel.connect,
    );
    setState(() {
      _followed = followed;
      _busy = false;
    });
    await followed.start();
  }

  void _switch(bool follow) {
    if (follow == _follow) return;
    _follow = follow;
    widget.onFollow?.call(follow);
    _enter();
  }

  void _drop() {
    final followed = _followed;
    _followed = null;
    followed?.dispose();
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
    await _enter();
  }

  Widget _switcher() => SegmentedButton<bool>(
        key: const Key('phone-mode'),
        showSelectedIcon: false,
        style: const ButtonStyle(visualDensity: VisualDensity.compact),
        segments: const [
          ButtonSegment(value: true, icon: Icon(Icons.phonelink_rounded, size: 18), label: Text('In-sync with the phone')),
          ButtonSegment(value: false, icon: Icon(Icons.computer_rounded, size: 18), label: Text('Standalone')),
        ],
        selected: {_follow},
        onSelectionChanged: (s) => _switch(s.first),
      );

  Widget _page(List<Widget> children) => Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: children)),
          ),
        ),
      );

  Widget _following(FollowPhone followed) => StreamBuilder<ControllerClientState>(
        stream: followed.client.stateStream,
        initialData: followed.client.current,
        builder: (context, snap) {
          final state = snap.data ?? followed.client.current;
          if (state.status == ControllerStatus.connected || state.status == ControllerStatus.reconnecting) {
            return StudioShell(
              key: const ValueKey('phone-following'),
              session: RemoteSession(client: followed.client, connection: state),
              brand: 'RemoteTunes · $_name',
              modeSwitch: _switcher(),
              actions: [..._backButton('Play on the phone'), const WebSkinButton()],
            );
          }
          final lost = state.status == ControllerStatus.disconnected && state.message != null;
          return _page([
            if (!lost) const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text(lost ? PhoneApi.unreachable : 'Connecting to $_name…', textAlign: TextAlign.center),
            const SizedBox(height: 16),
            if (lost) FilledButton(key: const Key('phone-retry'), onPressed: _open, child: const Text('Try again')),
          ]);
        },
      );

  @override
  Widget build(BuildContext context) {
    if (_followed case final followed?) return _following(followed);
    if (_waiting) {
      return _page([
        const Icon(Icons.phone_android_rounded, size: 56),
        const SizedBox(height: 16),
        Text('Connected to $_name', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 20),
        _switcher(),
        const SizedBox(height: 20),
        FilledButton(key: const Key('phone-continue'), autofocus: true, onPressed: _enter, child: const Text('Open the player')),
      ]);
    }
    final player = _player;
    if (player != null) {
      return ListenableBuilder(
        listenable: player,
        builder: (context, _) => StudioShell(
          key: ValueKey('phone-studio-$_reading'),
          session: player,
          brand: 'RemoteTunes · $_name',
          modeSwitch: _switcher(),
          actions: [
            ..._backButton('Back to the remote'),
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
