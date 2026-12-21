/// Get songs and extras (Karaoke ⋮, and the empty Karaoke screen): scan the QR of a phone that shares (share_nearby_screen.dart),
/// or paste the link of a MEGA folder (kept for *Check for updates*); tick what to get, and copy it. Later, the same: only what
/// is new or changed comes.
library;

import 'dart:async';

import 'package:flutter/material.dart' hide KeepAlive;
import 'package:flutter/services.dart';

import '../../core/file_access.dart';
import '../../core/keep_alive.dart';
import '../../core/network_addresses.dart' as net;
import '../../core/screen_awake.dart';
import '../controller/qr_scan_screen.dart';
import '../library/import_actions.dart' show ProgressDialog;
import '../library/import_service.dart' show ImportProgress;
import '../tv/tv_copy.dart' show CopyProgress, remoteTunesRoot, sizeText;
import 'mega_folder.dart';
import 'mega_get.dart';
import 'mega_get.dart' as mega show copyMega;
import 'mega_record.dart';
import 'nearby_get.dart';
import 'online_news.dart';
import 'share_files.dart';
import 'share_qr.dart';

/// Copies [todo] of [list] from [qr], telling how it goes (a test gives its own).
typedef NearbyCopyMaker = NearbyCopy Function(ShareQr qr, ShareList list, List<ShareFile> todo, void Function(CopyProgress p) onProgress);

/// Copies [todo] of the MEGA folder [link], telling how it goes and what came (a test gives its own).
typedef MegaCopyMaker = GetJob Function(MegaLink link, List<MegaFile> todo, void Function(CopyProgress p) onProgress, void Function(String rel, int ts) onTaken);

const _limitText = "MEGA's free download limit is reached for now. What came is kept; try again in a few hours.";

Future<String?> _clipboard() async => (await Clipboard.getData(Clipboard.kTextPlain))?.text;

Future<String?> _typeLink(BuildContext context) {
  final field = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('The link'),
      content: TextField(
        key: const Key('get-link-field'),
        controller: field,
        autofocus: true,
        decoration: const InputDecoration(hintText: 'https://mega.nz/folder/…'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const Key('get-link-ok'), onPressed: () => Navigator.of(context).pop(field.text), child: const Text('OK')),
      ],
    ),
  ).whenComplete(field.dispose);
}

/// Room kept free beyond what is copied.
const _spare = 50 * 1000 * 1000;

Future<ShareQr?> _scanShare(BuildContext context) async {
  final got = await Navigator.of(context).push<Object?>(MaterialPageRoute(
    builder: (_) => const QrScanScreen(
      read: ShareQr.parse,
      title: 'Scan the QR',
      hint: 'On the other phone: Karaoke ⋮ > Share songs and extras, then point this camera at its QR code.',
      wrong: "That QR code isn't a share. On the other phone: Karaoke ⋮ > Share songs and extras.",
      typeInstead: 'Back',
    ),
  ));
  return got is ShareQr ? got : null;
}

/// True when files came (the songs are then read again).
Future<bool> showGetNearby(
  BuildContext context, {
  String root = remoteTunesRoot,
  Future<ShareQr?> Function(BuildContext context)? scan,
  Future<ShareList?> Function(ShareQr qr)? fetch,
  NearbyCopyMaker? copy,
  Future<({int free, int total})?> Function()? room,
  Future<bool> Function()? canWrite,
  KeepAlive keepAlive = const KeepAlive(),
  Future<String?> Function()? clipboard,
  Future<String?> Function(BuildContext context)? typeLink,
  Future<MegaResult<MegaFolder>> Function(MegaLink link)? fetchMega,
  MegaCopyMaker? copyMega,
  Future<bool> Function()? wifi,
  String? builtInLink = builtInMegaLink,
  bool tv = false,
}) async =>
    await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => GetNearbyScreen(
        root: root,
        scan: scan ?? _scanShare,
        fetch: fetch ?? fetchShareList,
        copy: copy ?? (qr, list, todo, onProgress) => copyNearby(qr, list, todo, root: root, onProgress: onProgress),
        room: room ?? () => FileAccess().space(),
        canWrite: canWrite ?? () => FileAccess().canWriteAll(),
        keepAlive: keepAlive,
        clipboard: clipboard ?? _clipboard,
        typeLink: typeLink ?? _typeLink,
        fetchMega: fetchMega ?? fetchMegaFolder,
        copyMega: copyMega ??
            (link, todo, onProgress, onTaken) => mega.copyMega(root: root, link: link, files: todo, onProgress: onProgress, onTaken: onTaken),
        wifi: wifi ?? net.onWifi,
        builtInLink: builtInLink == null ? null : MegaLink.find(builtInLink),
        tv: tv,
      ),
    )) ??
    false;

class GetNearbyScreen extends StatefulWidget {
  const GetNearbyScreen({
    super.key,
    required this.root,
    required this.scan,
    required this.fetch,
    required this.copy,
    required this.room,
    required this.canWrite,
    required this.keepAlive,
    required this.clipboard,
    required this.typeLink,
    required this.fetchMega,
    required this.copyMega,
    required this.wifi,
    this.builtInLink,
    this.tv = false,
  });

  final String root;
  final Future<ShareQr?> Function(BuildContext context) scan;
  final Future<ShareList?> Function(ShareQr qr) fetch;
  final NearbyCopyMaker copy;
  final Future<({int free, int total})?> Function() room;
  final Future<bool> Function() canWrite;
  final KeepAlive keepAlive;
  final Future<String?> Function() clipboard;
  final Future<String?> Function(BuildContext context) typeLink;
  final Future<MegaResult<MegaFolder>> Function(MegaLink link) fetchMega;
  final MegaCopyMaker copyMega;
  final Future<bool> Function() wifi;

  /// The app's own folder (null: none; then a link is pasted).
  final MegaLink? builtInLink;

  /// On a TV: only the internet (no camera for a QR), bigger for the room, the remote starting on Check for updates, and
  /// the look at start.
  final bool tv;

  @override
  State<GetNearbyScreen> createState() => _GetNearbyScreenState();
}

class _GetNearbyScreenState extends State<GetNearbyScreen> {
  ShareQr? _qr;
  ShareList? _list;
  Map<String, ShareFile> _mine = const {};
  Map<String, ({int files, int bytes})> _missing = const {};
  final Set<String> _ticked = {};
  bool _busy = false;
  bool _came = false;
  bool _noAccess = false;
  String? _message;

  /// From the internet: a pasted link (kept on the phone), the folder listed and its files by place, while they are listed.
  MegaLink? _kept;
  MegaLink? get _link => _kept ?? widget.builtInLink;
  MegaLink? _online;
  Map<String, MegaFile> _megaFiles = const {};

  bool _checkAtStart = true;

  @override
  void initState() {
    super.initState();
    unawaited(keptMegaLink().then((l) {
      if (mounted) setState(() => _kept = l);
    }));
    if (widget.tv) {
      unawaited(onlineCheckOn().then((on) {
        if (mounted) setState(() => _checkAtStart = on);
      }));
    }
  }

  Future<void> _paste() async {
    var link = MegaLink.find(await widget.clipboard() ?? '');
    if (link == null) {
      if (!mounted) return;
      final typed = await widget.typeLink(context);
      if (typed == null || !mounted) return;
      link = MegaLink.find(typed);
      if (link == null) {
        setState(() => _message = "That isn't a MEGA folder link. It looks like https://mega.nz/folder/… with a # and a key after it.");
        return;
      }
    }
    await _listOnline(link);
  }

  Future<void> _forget() async {
    await forgetMegaLink();
    if (mounted) {
      setState(() {
        _kept = null;
        _message = null;
      });
    }
  }

  Future<void> _listOnline(MegaLink link) async {
    if (!await widget.canWrite()) {
      if (mounted) setState(() => _noAccess = true);
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
      _noAccess = false;
    });
    final r = await widget.fetchMega(link);
    if (!mounted) return;
    final MegaFolder folder;
    switch (r) {
      case MegaOk(:final value):
        folder = value;
      case MegaGone():
        setState(() {
          _busy = false;
          _message = 'That folder is not there any more. Ask for a new link.';
        });
        return;
      case MegaLimit():
        setState(() {
          _busy = false;
          _message = _limitText;
        });
        return;
      case MegaOffline():
        setState(() {
          _busy = false;
          _message = "MEGA can't be reached. Is this phone on the internet?";
        });
        return;
    }
    final pasted = link.text != widget.builtInLink?.text;
    if (pasted) await keepMegaLink(link);
    final here = shareFilesUnder(widget.root);
    final taken = await megaTaken();
    final adopt = megaAdopt(folder.files, here, taken);
    await megaRecord(adopt);
    final mine = megaMine(folder.files, here, {...taken, ...adopt});
    final theirs = megaTheirs(folder.files);
    final missing = missingByKind(theirs, mine);
    if (!mounted) return;
    setState(() {
      if (pasted) _kept = link;
      _online = link;
      _qr = null;
      _megaFiles = {for (final f in folder.files) f.rel: f};
      _list = (name: 'the internet', files: theirs, numbers: const {});
      _mine = mine;
      _missing = missing;
      _ticked
        ..clear()
        ..addAll([for (final e in missing.entries) if (e.value.files > 0 && !shareUntickedKinds.contains(e.key)) e.key]);
      _busy = false;
    });
  }

  Future<void> _scan() async {
    final qr = await widget.scan(context);
    if (qr == null || !mounted) return;
    if (!await widget.canWrite()) {
      if (mounted) setState(() => _noAccess = true);
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
      _noAccess = false;
    });
    final list = await widget.fetch(qr);
    if (!mounted) return;
    if (list == null) {
      setState(() {
        _busy = false;
        _list = null;
        _message = 'The other phone is not there any more. Is its share screen still open, on the same Wi-Fi?';
      });
      return;
    }
    final mine = shareFilesUnder(widget.root);
    final missing = missingByKind(list.files, mine);
    setState(() {
      _qr = qr;
      _online = null;
      _list = list;
      _mine = mine;
      _missing = missing;
      _ticked
        ..clear()
        ..addAll([for (final e in missing.entries) if (e.value.files > 0 && !shareUntickedKinds.contains(e.key)) e.key]);
      _busy = false;
    });
  }

  List<ShareFile> get _todo => toFetch(_list!.files, _mine, _ticked);

  Future<void> _get() async {
    final todo = _todo;
    if (todo.isEmpty) return;
    final bytes = todo.fold<int>(0, (s, f) => s + f.size);
    final room = await widget.room();
    if (!mounted) return;
    if (room != null && room.free < bytes + _spare) {
      setState(() => _message = 'Not enough room: ${sizeText(bytes + _spare - room.free)} more is needed. Untick something, or make room on this phone.');
      return;
    }
    final online = _online;
    // (A TV has no mobile data.)
    if (online != null && !widget.tv && !await widget.wifi()) {
      if (!mounted) return;
      final go = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          key: const Key('get-mobile-data'),
          content: Text('This uses mobile data: ${sizeText(bytes)}.'),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
            FilledButton(key: const Key('get-mobile-go'), onPressed: () => Navigator.of(context).pop(true), child: const Text('Get them')),
          ],
        ),
      );
      if (go != true) return;
    }
    if (!mounted) return;
    final progress = ValueNotifier<ImportProgress?>(null);
    void onProgress(CopyProgress p) => progress.value = ImportProgress(p.n, p.of, '${sizeText(p.done)} of ${sizeText(p.total)} · ${p.file.split('/').last}');
    final taken = <String, int>{};
    final GetJob job;
    if (online != null) {
      job = widget.copyMega(online, [for (final f in todo) if (_megaFiles[f.rel] != null) _megaFiles[f.rel]!], onProgress, (rel, ts) => taken[rel] = ts);
    } else {
      final nearby = widget.copy(_qr!, _list!, todo, onProgress);
      job = (run: nearby.run.then((r) => (ok: r.ok, failed: r.failed, limit: false)), stop: nearby.stop);
    }
    var stopped = false;
    unawaited(widget.keepAlive.hold('get-nearby', 'Getting songs and extras'));
    unawaited(showDialog<void>(
      context: context,
      barrierDismissible: false,
      // (Back does not close it while it copies: Stop does.)
      builder: (_) => PopScope(
        canPop: false,
        child: ProgressDialog(
          key: const Key('get-copying'),
          title: 'Getting songs and extras',
          progress: progress,
          onStop: () {
            stopped = true;
            job.stop();
          },
        ),
      ),
    ));
    setState(() => _busy = true);
    final r = await ScreenAwake.during(() => job.run);
    unawaited(widget.keepAlive.release('get-nearby'));
    await megaRecord(taken);
    if (!mounted) return;
    _busy = false;
    Navigator.of(context).pop();
    progress.dispose();
    setState(() {
      _came = _came || r.ok > 0;
      final again = online != null ? 'tap Check for updates' : 'scan again';
      _message = r.limit
          ? _limitText
          : stopped
              ? 'Stopped; $again to go on.'
              : r.failed == 0
                  ? 'All copied: ${r.ok} ${r.ok == 1 ? 'file' : 'files'}.'
                  : '${r.ok} copied, ${r.failed} did not come; $again to finish.';
      _list = null;
    });
  }

  @override
  Widget build(BuildContext context) => widget.tv
      // Read across a room.
      ? MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)), child: Builder(builder: _page))
      : _page(context);

  Widget _page(BuildContext context) {
    final theme = Theme.of(context);
    final list = _list;
    final upToDate = list != null && _missing.values.every((m) => m.files == 0);
    final todo = list == null ? const <ShareFile>[] : _todo;
    final bytes = todo.fold<int>(0, (s, f) => s + f.size);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) Navigator.of(context).pop(_came);
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Get songs and extras'),
          leading: BackButton(onPressed: () => Navigator.of(context).pop(_came)),
        ),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          if (list == null && !widget.tv) ...[
            Text('From a phone nearby', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            const Text('Get the songs, sound fonts, videos and pictures of a phone nearby. On that phone: Karaoke ⋮ > Share songs and extras. Both on the same Wi-Fi (or this one on its hotspot).'),
            const SizedBox(height: 16),
            FilledButton.icon(key: const Key('get-scan'), onPressed: _busy ? null : _scan, icon: const Icon(Icons.qr_code_scanner_rounded), label: const Text('Scan the QR')),
            const SizedBox(height: 32),
          ],
          if (list == null) ...[
            Text('From the internet', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(_link == null
                ? 'Copy the link you were sent (a MEGA folder link), then tap Paste the link.'
                : _kept == null
                    ? 'Gets the songs and extras from the internet; later only what is new or changed.'
                    : 'Gets only what is new or changed in the folder of your link.'),
            const SizedBox(height: 16),
            if (_link == null)
              FilledButton.tonalIcon(key: const Key('get-paste'), onPressed: _busy ? null : _paste, icon: const Icon(Icons.content_paste_rounded), label: const Text('Paste the link'))
            else ...[
              FilledButton.tonalIcon(key: const Key('get-check'), autofocus: widget.tv, onPressed: _busy ? null : () => _listOnline(_link!), icon: const Icon(Icons.cloud_download_rounded), label: const Text('Check for updates')),
              Wrap(spacing: 8, children: [
                TextButton(key: const Key('get-other'), onPressed: _busy ? null : _paste, child: const Text('Use another link')),
                if (_kept != null) TextButton(key: const Key('get-forget'), onPressed: _busy ? null : _forget, child: Text(widget.builtInLink == null ? 'Forget the link' : "Back to the app's own link")),
              ]),
            ],
            if (widget.tv)
              SwitchListTile(
                key: const Key('get-auto'),
                contentPadding: EdgeInsets.zero,
                value: _checkAtStart,
                onChanged: (v) {
                  setState(() => _checkAtStart = v);
                  unawaited(setOnlineCheck(v));
                },
                title: const Text('Look for new songs when the TV starts'),
                subtitle: const Text('It only says so; nothing comes without Get them.'),
              ),
          ],
          if (_busy) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
          if (_noAccess) ...[
            const SizedBox(height: 16),
            const Text('The app needs access to the phone\'s files to put them in RemoteTunes.'),
            const SizedBox(height: 8),
            FilledButton(key: const Key('get-allow'), onPressed: () => FileAccess().openSettings(), child: const Text('Allow access to files')),
          ],
          if (list != null) ...[
            Text(list.name.isEmpty ? 'From the other phone' : 'From ${list.name}', style: theme.textTheme.titleMedium),
            if (upToDate) const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Text('Everything is up to date.')),
            for (final e in _missing.entries)
              CheckboxListTile(
                key: Key('get-kind-${e.key}'),
                contentPadding: EdgeInsets.zero,
                value: _ticked.contains(e.key),
                onChanged: e.value.files == 0 ? null : (v) => setState(() => v == true ? _ticked.add(e.key) : _ticked.remove(e.key)),
                title: Text(shareKinds[e.key]!),
                subtitle: Text(e.value.files == 0 ? 'Up to date' : '${e.value.files} ${e.value.files == 1 ? 'file' : 'files'}, ${sizeText(e.value.bytes)}'),
              ),
            if (!upToDate) ...[
              const SizedBox(height: 12),
              FilledButton(key: const Key('get-them'), onPressed: todo.isEmpty ? null : _get, child: Text(todo.isEmpty ? 'Get them' : 'Get them (${sizeText(bytes)})')),
            ],
          ],
          if (_message != null) Padding(padding: const EdgeInsets.only(top: 16), child: Text(_message!, key: const Key('get-message'))),
          if (_came) ...[
            const SizedBox(height: 12),
            OutlinedButton(key: const Key('get-done'), onPressed: () => Navigator.of(context).pop(true), child: const Text('Done')),
          ],
        ]),
      ),
    );
  }
}
