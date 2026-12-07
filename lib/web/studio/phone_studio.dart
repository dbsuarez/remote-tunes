/// The studio when this page was served by a phone: the three choices of "Where should the music play?"
/// all work here (see `play_where.dart`).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../core/computer_hop.dart';
import '../../core/constants.dart';
import '../../features/cloud/cloud_models.dart';
import '../../features/cloud/cloud_pickers.dart';
import '../../features/controller/controller_client.dart';
import '../../features/controller/remote_session.dart';
import '../play_where.dart';
import '../web_crossfade.dart';
import '../web_skin.dart';
import 'browser_audio.dart';
import 'cloud_session.dart';
import 'cloud_studio.dart';
import 'phone_api.dart';
import 'phone_follow.dart';
import 'studio_shell.dart';

/// The phone that served the page (null: the page is the one on the internet). Set in `main_web.dart`.
final webPhoneProvider = Provider<PhoneApi?>((ref) => null);

/// The digits and the way back, when the page was jumped to from the one on the internet.
final webHopProvider = Provider<ComputerHop?>((ref) => null);

/// Leaves this page for another address, in the same tab (null: not in a browser).
final webGoToProvider = Provider<void Function(String url)?>((ref) => null);

class PhoneStudio extends ConsumerStatefulWidget {
  const PhoneStudio({super.key, required this.api, this.audio, this.socket, this.initial, this.onChoice, this.ask = false, this.onAsk, this.hopCode, this.back, this.goTo});

  final PhoneApi api;

  /// Opens the web sockets (a test passes its own).
  final SocketOpener? socket;

  /// What was chosen last time, and where to remember a new choice.
  final PlayChoice? initial;
  final ValueChanged<PlayChoice>? onChoice;

  /// The question is put at every start.
  final bool ask;
  final ValueChanged<bool>? onAsk;

  /// The digits that came with a jump from the internet page: typed for the person.
  final String? hopCode;

  /// Where that page is, and how to go there.
  final String? back;
  final void Function(String url)? goTo;

  /// What makes the sound (a test passes a fake).
  final BrowserAudio Function()? audio;

  @override
  ConsumerState<PhoneStudio> createState() => _PhoneStudioState();
}

class _PhoneStudioState extends ConsumerState<PhoneStudio> {
  final _code = TextEditingController();
  CloudPlayer? _player;
  FollowPhone? _followed;
  late PlayChoice _choice = widget.initial ?? PlayChoice.inSync;
  late bool _ask = widget.ask;

  /// Paired, nothing started yet: one press is needed, as browsers play nothing on a page nobody touched.
  bool _waiting = false;

  /// At that first press, the question itself (else just "Open the player"). A jump already answered it.
  late bool _asking = widget.hopCode == null && (widget.ask || widget.initial == null);

  /// The Cloud Library or this computer's files are shown (they look after themselves).
  bool _elsewhere = false;
  bool _cloudThere = false;
  bool _hopped = false;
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
    _cloudThere = hello.cloud;
    var paired = hello.paired;
    String? refused;
    if (widget.hopCode case final code? when !_hopped) {
      _hopped = true;
      if (!paired) {
        refused = await widget.api.pair(code);
        if (!mounted) return;
        paired = refused == null;
      }
    }
    setState(() {
      _busy = false;
      _message = refused;
      _drop();
      _waiting = paired;
    });
  }

  /// Starts the chosen way.
  Future<void> _enter() async {
    setState(() {
      _drop();
      _waiting = false;
      _message = null;
      _elsewhere = _choice.standalone && _choice.from != PlayFrom.phone;
      _busy = false;
    });
    if (_elsewhere) return;
    if (_choice.standalone) return _load();
    final followed = FollowPhone(
      api: widget.api,
      audio: CrossfadeAudio(widget.audio ?? JustAudioBrowser.new),
      socket: widget.socket ?? WebSocketChannel.connect,
      sound: _choice == PlayChoice.inSync,
      onTakenBack: _takenBack,
    );
    setState(() => _followed = followed);
    await followed.start();
  }

  String? _whyNot(PlayChoice c) {
    if (!c.standalone) return null;
    if (c.from == PlayFrom.cloud && !_cloudThere) return 'The phone has no Cloud Library set up.';
    if (c.from == PlayFrom.files && ref.read(localSongPickerProvider) == null) return 'This browser cannot pick files.';
    return null;
  }

  void _setAsk(bool v) {
    _ask = v;
    widget.onAsk?.call(v);
  }

  /// "This phone" was chosen on the phone: the page goes on as its remote. What this computer
  /// likes is not changed by that.
  void _takenBack() {
    if (!mounted) return;
    _choice = PlayChoice.onPhone;
    _enter();
  }

  /// The music goes back to the phone when that is what was chosen (leaving it any other way pauses it).
  Future<void> _take(PlayChoice c) async {
    if (c == PlayChoice.onPhone) await _followed?.handBack();
    _choice = c;
    widget.onChoice?.call(c);
    if (mounted) await _enter();
  }

  Future<void> _pickWhere() async {
    final c = await showPlayWhere(context, current: _choice, whyNot: _whyNot, ask: _ask, onAsk: _setAsk);
    if (c != null && c != _choice && mounted) await _take(c);
  }

  void _drop() {
    final followed = _followed;
    _followed = null;
    followed?.dispose();
    _player?.removeListener(_problems);
    _player?.dispose();
    _player = null;
    _elsewhere = false;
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
          audio: CrossfadeAudio(widget.audio ?? JustAudioBrowser.new),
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
    // The first time here (or when asked to), the question comes before the music.
    if (_asking) {
      setState(() {
        _busy = false;
        _message = null;
        _waiting = true;
      });
      return;
    }
    await _enter();
  }

  Widget get _where => PlayWhereButton(choice: _choice, onPressed: _pickWhere);

  List<WebMenuItem> get _menu => [
        // Back where this page was jumped to from, or the page on the internet when the address was typed.
        if (widget.goTo != null)
          WebMenuItem(
            key: const Key('phone-back'),
            icon: Icons.public_rounded,
            label: widget.back != null ? 'Back to the web page' : 'Go to the online page',
            run: () async {
              await _followed?.handBack();
              widget.goTo?.call(widget.back ?? AppConstants.webControllerUrl);
            },
          ),
      ];

  Widget _page(List<Widget> children) => Scaffold(
        body: Center(
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: children)),
            ),
          ),
        ),
      );

  Widget _start() {
    // A remembered choice that cannot be had today is not offered as it is.
    if (_whyNot(_choice) != null) {
      _choice = PlayChoice.inSync;
      _asking = true;
    }
    return _page([
      const Icon(Icons.phone_android_rounded, size: 40),
      const SizedBox(height: 8),
      Text('Connected to $_name', textAlign: TextAlign.center),
      const SizedBox(height: 16),
      if (_asking)
        PlayWhereForm(value: _choice, onChanged: (c) => _choice = c, whyNot: _whyNot, ask: _ask, onAsk: _setAsk)
      else
        Text('Playing on: ${_choice.label}', textAlign: TextAlign.center),
      const SizedBox(height: 16),
      FilledButton(key: const Key('phone-continue'), autofocus: true, onPressed: () => _take(_choice), child: Text(_asking ? 'Start' : 'Open the player')),
      if (!_asking) TextButton(key: const Key('phone-change'), onPressed: () => setState(() => _asking = true), child: const Text('Change where it plays')),
    ]);
  }

  Widget _following(FollowPhone followed) => StreamBuilder<ControllerClientState>(
        stream: followed.client.stateStream,
        initialData: followed.client.current,
        builder: (context, snap) {
          final state = snap.data ?? followed.client.current;
          if (state.status == ControllerStatus.connected || state.status == ControllerStatus.reconnecting) {
            return StudioShell(
              key: ValueKey('phone-following-${_choice.code}'),
              session: RemoteSession(client: followed.client, connection: state),
              brand: 'RemoteTunes · $_name',
              modeSwitch: _where,
              actions: [WebMoreButton(items: _menu)],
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
    if (_waiting) return _start();
    if (_elsewhere) {
      final cloud = _choice.from == PlayFrom.cloud;
      return CloudStudio(
        key: ValueKey('phone-elsewhere-${_choice.code}'),
        files: !cloud,
        fromPhone: cloud ? widget.api.cloud : null,
        audio: widget.audio,
        modeSwitch: _where,
        menu: _menu,
      );
    }
    final player = _player;
    if (player != null) {
      player.crossfade = Duration(seconds: ref.watch(webCrossfadeProvider));
      return ListenableBuilder(
        listenable: player,
        builder: (context, _) => StudioShell(
          key: ValueKey('phone-studio-$_reading'),
          session: player,
          brand: 'RemoteTunes · $_name',
          modeSwitch: _where,
          actions: [
            IconButton(key: const Key('phone-refresh'), tooltip: 'Read the songs again', icon: const Icon(Icons.refresh_rounded), onPressed: _busy ? null : _load),
            WebMoreButton(items: [crossfadeMenuItem(context, ref), ..._menu]),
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
