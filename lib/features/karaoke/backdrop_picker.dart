/// Choosing a background video or picture by what it looks like: a screen of small pictures, as a grid or a list (the button at
/// the top right), one folder at a time or all of them.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'stage_backdrop.dart';

/// The small pictures of videos, made by Android (null: none can be made, or not a phone).
class VideoThumbs {
  static const _channel = MethodChannel('remotetunes/thumbs');
  static final _made = <String, Future<String?>>{};

  static Future<String?> of(String path) => _made.putIfAbsent(path, () async {
        try {
          return await _channel.invokeMethod<String>('video', {'path': path});
        } catch (_) {
          return null;
        }
      });

  /// Looks again (a video may have been replaced by another of the same name).
  static void forget() => _made.clear();
}

const backdropAsListKey = 'karaoke_backdrops_as_list';

/// The file chosen, or null.
Future<String?> pickBackdropFile(
  BuildContext context, {
  required List<String> files,
  required String root,
  required String title,
  required String emptyText,
  required bool video,
  required String listKey,
  String? current,
}) =>
    Navigator.of(context, rootNavigator: true).push<String>(MaterialPageRoute(
      builder: (_) => BackdropPicker(files: files, root: root, title: title, emptyText: emptyText, video: video, listKey: listKey, current: current),
    ));

class BackdropPicker extends StatefulWidget {
  const BackdropPicker({super.key, required this.files, required this.root, required this.title, required this.emptyText, required this.video, required this.listKey, this.current, this.isOn, this.onToggle});

  final List<String> files;

  /// The folder they are in: the folders inside it are shown to choose from.
  final String root;
  final String title;
  final String emptyText;
  final bool video;

  /// What the keys of the files start with.
  final String listKey;

  /// The one used now.
  final String? current;

  /// To tick several instead of choosing one: which are ticked, and what a tap does.
  final bool Function(String path)? isOn;
  final Future<void> Function(String path, bool on)? onToggle;

  @override
  State<BackdropPicker> createState() => _BackdropPickerState();
}

class _BackdropPickerState extends State<BackdropPicker> {
  bool _list = false;

  /// The folder shown (null: all).
  String? _folder;

  String _folderOf(String path) => StageBackdrop.folderOf(path, widget.root);

  static String _nameOf(String path) {
    final n = path.split(RegExp(r'[\\/]')).last;
    final dot = n.lastIndexOf('.');
    return dot > 0 ? n.substring(0, dot) : n;
  }

  @override
  void initState() {
    super.initState();
    VideoThumbs.forget();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _list = p.getBool(backdropAsListKey) ?? false);
    }).catchError((_) {});
  }

  void _switch() {
    setState(() => _list = !_list);
    SharedPreferences.getInstance().then((p) => p.setBool(backdropAsListKey, _list)).catchError((_) => false);
  }

  Future<void> _tap(String path) async {
    final isOn = widget.isOn;
    if (isOn == null) return Navigator.pop(context, path);
    await widget.onToggle?.call(path, !isOn(path));
    if (mounted) setState(() {});
  }

  bool _marked(String path) => widget.isOn?.call(path) ?? path == widget.current;

  @override
  Widget build(BuildContext context) {
    final folders = {for (final f in widget.files) _folderOf(f)}.toList();
    final shown = [for (final f in widget.files) if (_folder == null || _folderOf(f) == _folder) f];
    final primary = Theme.of(context).colorScheme.primary;
    final ticking = widget.isOn != null;
    Widget mark(bool on) => Icon(on ? Icons.check_circle_rounded : Icons.circle_outlined, color: on ? primary : Colors.white70);
    // One left out is faint.
    Widget seen(String path, Widget child) => ticking && !_marked(path) ? Opacity(opacity: 0.3, child: child) : child;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          IconButton(
            key: const Key('backdrop-view'),
            tooltip: _list ? 'Show as a grid' : 'Show as a list',
            icon: Icon(_list ? Icons.grid_view_rounded : Icons.view_list_rounded),
            onPressed: _switch,
          ),
        ],
      ),
      body: SafeArea(
        child: widget.files.isEmpty
            ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(widget.emptyText, textAlign: TextAlign.center)))
            : Column(
                children: [
                  if (folders.length > 1)
                    SizedBox(
                      height: 52,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        children: [
                          for (final f in [null, ...folders])
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: Center(
                                child: ChoiceChip(
                                  key: Key('backdrop-folder-${f ?? 'all'}'),
                                  label: Text(f == null ? 'All' : (f.isEmpty ? 'Other' : f)),
                                  selected: _folder == f,
                                  showCheckmark: false,
                                  onSelected: (_) => setState(() => _folder = f),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: _list
                        ? ListView.builder(
                            key: Key(widget.listKey),
                            itemCount: shown.length,
                            itemBuilder: (_, i) {
                              final folder = _folderOf(shown[i]);
                              return ListTile(
                                key: ValueKey('${widget.listKey}-$i'),
                                selected: _marked(shown[i]),
                                leading: ClipRRect(borderRadius: BorderRadius.circular(8), child: SizedBox(width: 96, height: 54, child: seen(shown[i], BackdropThumb(key: ValueKey(shown[i]), path: shown[i], video: widget.video)))),
                                title: Text(_nameOf(shown[i]), maxLines: 1, overflow: TextOverflow.ellipsis),
                                subtitle: folder.isEmpty ? null : Text(folder),
                                trailing: ticking || _marked(shown[i]) ? mark(_marked(shown[i])) : null,
                                onTap: () => _tap(shown[i]),
                              );
                            },
                          )
                        : GridView.builder(
                            key: Key(widget.listKey),
                            padding: const EdgeInsets.all(12),
                            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 240, childAspectRatio: 16 / 9, mainAxisSpacing: 10, crossAxisSpacing: 10),
                            itemCount: shown.length,
                            itemBuilder: (_, i) {
                              final folder = _folderOf(shown[i]);
                              final now = _marked(shown[i]);
                              return Material(
                                key: ValueKey('${widget.listKey}-$i'),
                                clipBehavior: Clip.antiAlias,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: now ? BorderSide(color: primary, width: 3) : BorderSide.none),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    seen(shown[i], BackdropThumb(key: ValueKey(shown[i]), path: shown[i], video: widget.video)),
                                    Align(
                                      alignment: Alignment.bottomLeft,
                                      child: Container(
                                        width: double.infinity,
                                        padding: const EdgeInsets.fromLTRB(10, 14, 10, 6),
                                        decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Colors.black87])),
                                        child: Text(
                                          folder.isEmpty || _folder != null ? _nameOf(shown[i]) : '$folder  ·  ${_nameOf(shown[i])}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(color: Colors.white, fontSize: 12),
                                        ),
                                      ),
                                    ),
                                    if (ticking || now) Positioned(top: 8, right: 8, child: mark(now)),
                                    Material(type: MaterialType.transparency, child: InkWell(onTap: () => _tap(shown[i]))),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// What a picture or a video looks like, small.
class BackdropThumb extends StatelessWidget {
  const BackdropThumb({super.key, required this.path, required this.video});

  final String path;
  final bool video;

  @override
  Widget build(BuildContext context) {
    final plain = ColoredBox(color: const Color(0xFF2A2A32), child: Center(child: Icon(video ? Icons.movie_rounded : Icons.image_rounded, color: Colors.white38)));
    Widget picture(String p) => Image.file(File(p), fit: BoxFit.cover, cacheWidth: 400, gaplessPlayback: true, errorBuilder: (_, __, ___) => plain);
    if (!video) return picture(path);
    return FutureBuilder<String?>(
      future: VideoThumbs.of(path),
      builder: (_, snap) => snap.data == null ? plain : picture(snap.data!),
    );
  }
}
