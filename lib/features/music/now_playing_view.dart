import 'cover_colour.dart';
import 'stage_queue_panel.dart';
import 'playlist_picker.dart';
import 'package:flutter/material.dart';

import '../../core/haptics.dart';
import '../../core/models/enums.dart';
import '../../core/protocol/protocol.dart';
import '../../core/session/playback_session.dart';
import '../../core/widgets/edge_swipe.dart';
import '../../core/widgets/haptic_button.dart';
import '../../core/widgets/playback_widgets.dart';
import '../../core/widgets/swipe_songs.dart';
import 'landscape_player.dart';
import 'lyrics_view.dart';
import 'music_source.dart';
import 'night_screen.dart';
import 'cast_control.dart';
import 'now_playing_controls.dart';
import 'sleep_timer_dialog.dart';
import 'own_library.dart';
import 'queue_peek.dart';
import '../../core/app_orientation.dart';

/// The Now Playing screen, the same on both phones: a big cover, the title in
/// the accent color, favorite / shuffle / repeat / speed / sleep timer, the
/// transport controls, volume, lyrics and the queue peek sheet.
///
/// It works on a [PlaybackSession], so it does not matter whether the music is
/// on this phone or on another one.
/// How Now Playing behaves, from the settings (passed down as one thing, not eight).
class NowPlayingOptions {
  const NowPlayingOptions({
    this.swipeSongs = false,
    this.landscape = false,
    this.lyricsStage = false,
    this.lyricsStagePortrait = false,
    this.visualizerOnCover = false,
    this.visualizerPosition = Alignment.bottomCenter,
    this.coverColours = false,
    this.coverFile,
  });

  /// The page takes its colour from the song's cover (see cover_colour.dart), and how a cover file is read (null: only covers
  /// from an address are, as in the web app).
  final bool coverColours;
  final ImageProvider Function(String path)? coverFile;

  /// A sideways swipe changes the song.
  final bool swipeSongs;

  /// Turning the phone on its side opens the sideways player (and a button on the cover does too).
  final bool landscape;

  /// The full-screen lyrics are the new view (with backgrounds), not the old one.
  final bool lyricsStage;

  /// ... and also with the phone upright (else upright keeps the old view, with the cover and the title).
  final bool lyricsStagePortrait;

  /// The visualizer goes over the dimmed cover, and gives way to the lyrics.
  final bool visualizerOnCover;

  /// Where on the cover the visualizer sits (when it is on the cover).
  final Alignment visualizerPosition;
}

class NowPlayingView extends StatefulWidget {
  const NowPlayingView({
    super.key,
    required this.session,
    this.header,
    this.extras,
    this.onOpenLibrary,
    this.lyricsRequests,
    this.visualizer,
    this.visualizerOn,
    this.onVisualizer,
    this.cast,
    this.options = const NowPlayingOptions(),
    this.picture,
    this.onNight,
  });

  /// Takes the cover's place (a video). Nothing is drawn over it, there are no lyrics or favorite, and the button for
  /// the night screen sits where the heart is.
  final Widget? picture;

  /// What "night screen" does instead (a video must stay on show).
  final VoidCallback? onNight;

  /// Sends the music to a TV (null: none, e.g. when controlling another phone).
  final CastControl? cast;

  /// How this screen behaves (from the settings).
  final NowPlayingOptions options;

  /// Whether the visualizer shows, and what switches it (null: no visualizer, e.g. when controlling another phone).
  final bool? visualizerOn;
  final void Function(BuildContext context)? onVisualizer;

  /// Moving bars under the cover (built with whether music is playing).
  final Widget Function(bool isPlaying)? visualizer;

  final PlaybackSession session;

  /// Notifies to show the lyrics (from the menu).
  final Listenable? lyricsRequests;

  /// Shown above the cover (for example the switch to another music app).
  final Widget? header;

  /// Shown at the bottom of the page (for example "Play on this phone too").
  final Widget? extras;

  /// A swipe in from the left edge calls this (null: no left-edge swipe).
  final VoidCallback? onOpenLibrary;

  @override
  State<NowPlayingView> createState() => NowPlayingViewState();
}

class NowPlayingViewState extends State<NowPlayingView> {
  final DraggableScrollableController _sheet = DraggableScrollableController();

  PlaybackSession get session => widget.session;

  TiltWatcher? _tilt;
  bool _sidewaysOpen = false;
  bool _openedByTilt = false;

  @override
  void initState() {
    super.initState();
    _watchTilt();
  }

  /// With the app kept upright the turn is read from the phone's sensor. When the app turns with the phone, the screen's
  /// own shape tells it instead (see [didChangeDependencies]): a tablet is sideways by nature, which the sensor reads wrong.
  void _watchTilt() {
    if (widget.options.landscape && !AppOrientation.followPhone && _tilt == null) {
      _tilt = TiltWatcher(onChange: _tilted)..start();
    } else if ((!widget.options.landscape || AppOrientation.followPhone) && _tilt != null) {
      _tilt!.stop();
      _tilt = null;
    }
  }

  /// The phone was turned on its side (or stood up again). It only counts while this screen is the one in view.
  void _tilted(bool sideways) {
    if (!mounted || !widget.options.landscape) return;
    if (sideways) {
      final inView = TickerMode.of(context) && (ModalRoute.of(context)?.isCurrent ?? true);
      if (inView && !_sidewaysOpen && !widget.session.state.isExternal) _openSideways(byTilt: true);
    } else if (_sidewaysOpen && _openedByTilt) {
      Navigator.of(context, rootNavigator: true).maybePop();
    }
  }

  /// A phone (not a tablet: it has room for the page as it is) turned on its side, with the app turning too.
  bool? _phoneSideways;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.sizeOf(context);
    final sideways = AppOrientation.followPhone && size.width > size.height && size.shortestSide < 600;
    if (sideways == _phoneSideways) return;
    final was = _phoneSideways;
    _phoneSideways = sideways;
    if (was == null && !sideways) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _tilted(sideways));
  }

  void _openSideways({bool byTilt = false}) {
    if (_sidewaysOpen) return;
    _sidewaysOpen = true;
    _openedByTilt = byTilt;
    _live.value = widget.session;
    final nav = Navigator.of(context, rootNavigator: true);
    // Opened by turning the app with the phone: it turns back with it (it is not held sideways).
    final turns = byTilt && AppOrientation.followPhone;
    nav
        .push(MaterialPageRoute<void>(
          builder: (ctx) => LandscapePlayer(live: _live, holdSideways: !turns, onClose: () => Navigator.of(ctx).maybePop()),
        ))
        .whenComplete(() => _sidewaysOpen = false);
  }

  /// The player as it is now, for the night screen that lies over this one.
  late final ValueNotifier<PlaybackSession> _live = ValueNotifier(widget.session);

  @override
  void didUpdateWidget(NowPlayingView oldWidget) {
    super.didUpdateWidget(oldWidget);
    _watchTilt();
    // After this frame: the night screen may not be told to redraw in the middle of one.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _live.value = widget.session;
    });
  }

  void _night() {
    if (widget.onNight != null) return widget.onNight!();
    _live.value = widget.session;
    Navigator.of(context, rootNavigator: true)
        .push(MaterialPageRoute<void>(builder: (_) => MusicNightScreen(session: _live)));
  }

  /// The button on the cover's bottom-right corner (with the one for the sideways player beside it).
  Widget _nightButton() => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.options.landscape && !widget.session.state.isExternal)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Material(
                color: Colors.black54,
                shape: const CircleBorder(),
                child: IconButton(
                  key: const Key('sideways-button'),
                  tooltip: 'Sideways player',
                  iconSize: 22,
                  visualDensity: VisualDensity.compact,
                  color: Colors.white,
                  icon: const Icon(Icons.screen_rotation_rounded),
                  onPressed: _openSideways,
                ),
              ),
            ),
          _nightMaterial(),
        ],
      );

  Widget _nightMaterial() => Material(
        color: Colors.black54,
        shape: const CircleBorder(),
        child: IconButton(
          key: const Key('night-button'),
          tooltip: 'Night screen',
          iconSize: 22,
          visualDensity: VisualDensity.compact,
          color: Colors.white,
          icon: const Icon(Icons.brightness_low_rounded),
          onPressed: _night,
        ),
      );

  @override
  void dispose() {
    _tilt?.stop();
    _sheet.dispose();
    super.dispose();
  }

  /// A swipe in from the right edge raises the queue: first to the middle, then
  /// all the way up.
  void _raiseQueue() {
    if (!_sheet.isAttached) return;
    final mid = QueuePeekSheet.midSize;
    final target = _sheet.size < mid - 0.03 ? mid : QueuePeekSheet.fullSize;
    _sheet.animateTo(
      target,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  /// A tap or click outside the queue sheet (on the player behind it) slides it
  /// back down.
  void _lowerQueue(Offset local, double height) {
    if (!_sheet.isAttached) return;
    // Only a tap above the sheet counts, not one on the sheet itself.
    if (local.dy >= height * (1 - _sheet.size)) return;
    final rest = _sheet.pixelsToSize(QueuePeekSheet.handleHeight);
    if (_sheet.size <= rest + 0.02) return;
    _sheet.animateTo(
      rest,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  /// Runs a command; a refusal is shown as a plain message.
  Future<void> _run(Future<void> Function() command) async {
    try {
      await command();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(friendlyError(e))));
    }
  }

  /// Jumps [seconds] back or forward in the song.
  void _jump(PlaybackState p, int seconds) {
    final to = (p.positionSeconds + seconds).clamp(0, p.durationSeconds);
    _run(() => session.seek(to));
  }

  /// The small "add to a playlist" button on the cover's top-left corner (it gives that corner
  /// to *Show fullscreen* while the lyrics show).
  Widget? _playlistButton(BuildContext context, PlaybackState p) {
    final id = p.songId ?? 0;
    if (id <= 0 || p.isExternal) return null;
    return Material(
      color: Colors.black54,
      shape: const CircleBorder(),
      child: IconButton(
        tooltip: 'Add to a playlist',
        iconSize: 22,
        visualDensity: VisualDensity.compact,
        color: Colors.white,
        icon: const Icon(Icons.playlist_add_rounded),
        onPressed: () => addSongsToPlaylistFlow(context, session.source, [id]),
      ),
    );
  }

  Future<void> _openSleepTimer(PlaybackState p) async {
    final choice = await showSleepTimerDialog(context,
        secondsLeft: 0, waiting: false, offerFinishSong: true, onNight: _night);
    if (choice != null && mounted) _run(() => session.setSleepTimer(choice.minutes, finishSong: choice.finishSong));
  }

  /// Favorite, shuffle, repeat, volume and "more", right under the title. The sleep timer and the
  /// TV have a button there only while they are on.
  Widget _quickActions(PlaybackState p, bool enabled) {
    final cast = widget.cast;
    if (cast == null) return _quickRow(p, enabled);
    return ListenableBuilder(listenable: cast, builder: (context, _) => _quickRow(p, enabled));
  }

  Widget _quickRow(PlaybackState p, bool enabled) {
    final primary = Theme.of(context).colorScheme.primary;
    final hasSong = p.songId != null && p.songId! > 0;
    final repeatIcon = switch (p.repeatMode) {
      RepeatMode.one => Icons.repeat_one_rounded,
      _ => Icons.repeat_rounded,
    };
    final sleeping = p.sleepTimerSeconds > 0 || p.sleepAfterSong;
    final cast = widget.cast;
    final casting = cast?.tv;
    final count = 5 + (sleeping ? 1 : 0) + (casting != null ? 1 : 0);
    return LayoutBuilder(
      builder: (context, box) {
        // Many buttons need a little less room each on a narrow phone.
        final tight = box.maxWidth < count * 48;
        final row = Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            if (widget.picture != null)
              IconButton(key: const Key('yt-dim'), tooltip: 'Dim the screen', icon: const Icon(Icons.brightness_2_rounded), onPressed: _night)
            else
            HapticButton(
              kind: HapticKind.selection,
              tooltip: p.favorite
                  ? 'Remove from favorites'
                  : 'Add to favorites',
              onPressed: enabled && hasSong
                  ? () =>
                        _run(() => session.setFavorite(p.songId!, !p.favorite))
                  : null,
              icon: Icon(
                p.favorite
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                color: p.favorite ? primary : null,
              ),
            ),
            HapticButton(
              kind: HapticKind.selection,
              tooltip: p.shuffleEnabled ? 'Shuffle is on' : 'Shuffle is off',
              onPressed: enabled
                  ? () => _run(() => session.setShuffle(!p.shuffleEnabled))
                  : null,
              icon: Icon(
                Icons.shuffle_rounded,
                color: p.shuffleEnabled ? primary : null,
              ),
            ),
            HapticButton(
              kind: HapticKind.selection,
              tooltip: 'Repeat: ${p.repeatMode.label}',
              onPressed: enabled
                  ? () => _run(
                      () => session.setRepeat(switch (p.repeatMode) {
                        RepeatMode.off => RepeatMode.queue,
                        RepeatMode.queue => RepeatMode.one,
                        RepeatMode.one => RepeatMode.off,
                      }),
                    )
                  : null,
              icon: Icon(
                repeatIcon,
                color: p.repeatMode == RepeatMode.off ? null : primary,
              ),
            ),
            if (sleeping)
              SleepTimerControl(
              compact: true,
              secondsLeft: p.sleepTimerSeconds,
              afterSong: p.sleepAfterSong,
              onNight: _night,
              enabled: enabled,
              onSet: (m, finish) => _run(() => session.setSleepTimer(m, finishSong: finish)),
            ),
            if (casting != null)
              IconButton(
                key: const Key('cast-music'),
                tooltip: 'On $casting: tap to play on this phone',
                icon: Icon(Icons.cast_connected_rounded, color: primary),
                onPressed: () => cast!.toggle(context),
              ),
            VolumeButton(
              volume: p.volume,
              enabled: enabled,
              onChanged: (v) => _run(() => session.setVolume(v)),
            ),
            NowPlayingMore(
              speed: p.speed,
              enabled: enabled,
              onSpeed: (v) => _run(() => session.setSpeed(v)),
              onSleep: sleeping ? null : () => _openSleepTimer(p),
              visualizerOn: widget.onVisualizer == null ? null : widget.visualizerOn ?? false,
              onVisualizer: () => widget.onVisualizer?.call(context),
              onCast: cast == null || casting != null ? null : () => cast.toggle(context),
              onEdit: session.source is OwnLibrary && hasSong
                  ? () async {
                      if (await (session.source as OwnLibrary).editSong(context, p.songId!) && mounted) setState(() {});
                    }
                  : null,
            ),
          ],
        );
        if (!tight) return row;
        return Theme(
          data: Theme.of(context).copyWith(
            iconButtonTheme: IconButtonThemeData(
              style: IconButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ),
          child: row,
        );
      },
    );
  }

  /// Another app's music: its card, the buttons, volume and the sleep timer.
  Widget _external(PlaybackState p, bool enabled, Widget transport) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          if (widget.header != null) ...[
            widget.header!,
            const SizedBox(height: 12),
          ],
          NowPlayingCard(
            state: p,
            enabled: enabled,
            onSeek: (s) => _run(() => session.seek(s)),
            art: session.art(null, size: 64),
          ),
          const SizedBox(height: 8),
          transport,
          const SizedBox(height: 8),
          // The volume and the sleep timer are not in a row of quick actions here.
          VolumeSlider(
            volume: p.volume,
            enabled: enabled,
            onChanged: (v) => _run(() => session.setVolume(v)),
          ),
          const SizedBox(height: 8),
          SleepTimerControl(
            secondsLeft: p.sleepTimerSeconds,
            enabled: enabled,
            offerFinishSong: false,
            onSet: (m, _) => _run(() => session.setSleepTimer(m)),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final enabled = session.enabled;
    final p = session.state;

    // The queue peek rests along the bottom; the page keeps clear of it.
    return LayoutBuilder(
      builder: (context, box) {
        final peekSpace = p.isExternal ? 0.0 : QueuePeekSheet.handleHeight + 12;
        final transport = TransportControls(
          canSkip: p.canSkip,
          isPlaying: p.isPlaying,
          enabled: enabled,
          onPrevious: () => _run(session.previous),
          onToggle: () => _run(session.toggle),
          onNext: () => _run(session.next),
          onSeekBack: p.isExternal || p.durationSeconds <= 0 ? null : () => _jump(p, -10),
          onSeekForward: p.isExternal || p.durationSeconds <= 0 ? null : () => _jump(p, 10),
        );
        const top = 12.0;
        final bottom = 4 + peekSpace;
        return EdgeSwipe(
          enabled: enabled,
          onFromLeft: widget.onOpenLibrary,
          onFromRight: p.isExternal ? null : _raiseQueue,
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (e) => _lowerQueue(e.localPosition, box.maxHeight),
            child: Stack(
              children: [
                if (widget.options.coverColours && !p.isExternal && widget.picture == null)
                  Positioned.fill(child: CoverTint(path: p.localArtPath, url: p.localArtPath == null || widget.options.coverFile == null ? p.artUrl : null, fileImage: widget.options.coverFile)),
                if (p.isExternal)
                  _external(p, enabled, transport)
                else
                  // Fitted to the screen: it only scrolls on a very small one, or to what is below (the
                  // other phone's "Play on this phone too").
                  SwipeSongs(
                    enabled: widget.options.swipeSongs && enabled && p.canSkip,
                    onNext: () => _run(session.next),
                    onPrevious: () => _run(session.previous),
                    child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(16, top, 16, bottom),
                    child: Column(
                      children: [
                        NowPlayingCard(
                          hero: true,
                          state: p,
                          enabled: enabled,
                          onSeek: (s) => _run(() => session.seek(s)),
                          actions: _quickActions(p, enabled),
                          fill: NowPlayingFill(
                            height: box.maxHeight - top - bottom,
                            above: widget.header == null
                                ? null
                                : Padding(padding: const EdgeInsets.only(bottom: 8), child: widget.header!),
                            // The cover, with the lyrics button in its corner.
                            art: (side) => widget.picture ?? CoverWithLyrics(
                              cover: session.art((p.songId ?? 0) <= 0 ? null : p.songId, size: side, radius: 20),
                              size: side,
                              radius: 20,
                              openRequests: widget.lyricsRequests,
                              songId: p.songId,
                              title: p.title,
                              artist: p.artist,
                              positionSeconds: p.positionSeconds,
                              isPlaying: p.isPlaying,
                              enabled: enabled,
                              fetch: session.lyrics,
                              stageFullscreen: widget.options.lyricsStage,
                              stagePortrait: widget.options.lyricsStagePortrait,
                              onSeek: (s) => _run(() => session.seek(s)),
                              onToggle: enabled ? () => _run(session.toggle) : null,
                              onPrevious: enabled ? () => _run(session.previous) : null,
                              onNext: enabled ? () => _run(session.next) : null,
                              queuePanel: p.isExternal ? null : (ctx, close) => StageQueuePanel(session: session, onPicked: close),
                              // Top-left while the cover shows; the lyrics' fullscreen button
                              // has that corner when they show.
                              coverAction: _playlistButton(context, p),
                              cornerAction: _nightButton(),
                              overlayAlignment: widget.options.visualizerPosition,
                              overlay: widget.options.visualizerOnCover && widget.visualizer != null
                                  ? widget.visualizer!(p.isPlaying)
                                  : null,
                            ),
                            underCover: widget.visualizer != null && !widget.options.visualizerOnCover
                                ? Padding(
                                    padding: const EdgeInsets.only(top: 8),
                                    child: widget.visualizer!(p.isPlaying),
                                  )
                                : null,
                            transport: transport,
                          ),
                        ),
                        if (widget.extras != null) widget.extras!,
                      ],
                    ),
                  ),
                  ),
                if (!p.isExternal)
                  Positioned.fill(
                    child: QueuePeekSheet(
                      controller: _sheet,
                      source: session.source,
                      revision: p.queueRevision,
                      currentIndex: p.queueIndex,
                      enabled: enabled,
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
