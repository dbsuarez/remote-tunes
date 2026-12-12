import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'guide_doc.dart';
import '../../core/widgets/readable_width.dart';

/// A short guide to what the app does and how to use the parts that are not
/// obvious.
class HelpScreen extends StatefulWidget {
  const HelpScreen({super.key, this.loadGuide});

  /// Where the guide's text comes from (tests give their own).
  final Future<String> Function()? loadGuide;

  /// The guide bundled with the app (the same file as docs/22_USER_GUIDE.md).
  static const guideAsset = 'docs/22_USER_GUIDE.md';

  static const topics = <(String, String)>[
    (
      'Playing your music',
      'Library tab > + adds songs or a whole folder. Tap a song to play it. Now Playing has the controls, the lyrics (the button on the cover), the queue (swipe up the handle) and, behind ⋮, the sleep timer and more.'
    ),
    (
      'Sideways',
      'Turn the phone or tablet and the app turns with it: the tabs move to the left side and Now Playing puts the cover beside the controls. On a phone, turning it opens the big sideways player and plays a Tube-oke video full screen. Settings > Playback > Turn the screen with the phone keeps the app upright instead.'
    ),
    (
      'Hear this phone somewhere else',
      'Tap the icon at the top (Where should the music play?): A computer shows the address to open there; A TV finds the TVs. Both need the same Wi-Fi.'
    ),
    (
      'Use something else as the remote',
      'Another phone: tap the icon at the top > Another phone (the playing phone must have Let others control this phone switched on). A web page: menu > Remote playback, then type its room code on the page.'
    ),
    (
      'Music that is not on the phone',
      'Cloud Library (your own songs, stored online), Online Library (free music) and Play a link, all in the Library.'
    ),
    (
      'Sleep, sing, listen to books',
      'Menu > Ambience for calming sounds, menu > Karaoke to sing, and the Audiobooks category for books.'
    ),
    (
      'Privacy and updates',
      'Your music stays on your own devices unless you upload it to your Cloud Library. Settings > App updates installs a newer version; the menu has What is new.'
    ),
  ];

  @override
  State<HelpScreen> createState() => _HelpScreenState();
}

class _HelpScreenState extends State<HelpScreen> {
  GuideDoc? _guide;
  bool _failed = false;
  String _query = '';
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// The bundled guide, read here and not with `loadString`, which hands a file over 50 KB to another isolate (the
  /// guide is that big now, and a test with a fake clock then never sees it arrive).
  static Future<String> _readGuide() async {
    final data = await rootBundle.load(HelpScreen.guideAsset);
    return utf8.decode(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
  }

  Future<void> _load() async {
    try {
      final text = await (widget.loadGuide ?? _readGuide)();
      if (mounted) setState(() => _guide = GuideDoc.parse(text));
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final guide = _guide;
    final searching = _query.trim().isNotEmpty;
    final found = guide?.search(_query) ?? const <GuideSection>[];
    return Scaffold(
      appBar: AppBar(title: const Text('Help')),
      body: ReadableWidth(child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // The quick start stays up top; the full guide is below it.
            if (!searching)
              for (final (title, text) in HelpScreen.topics) ...[
                Text(title, style: theme.textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(text,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                const SizedBox(height: 20),
              ],
            Text('The full guide', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Search the guide (try "crossfade")',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: searching
                    ? IconButton(
                        tooltip: 'Clear',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => setState(() {
                          _search.clear();
                          _query = '';
                        }),
                      )
                    : null,
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: 8),
            if (_failed)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('The guide could not be opened.'),
              )
            else if (guide == null)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (found.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Nothing in the guide matches that.'),
              )
            else ...[
              if (!searching)
                for (final b in guide.intro) guideBlockWidget(context, b),
              for (final section in found)
                ExpansionTile(
                  // A new key when searching, so matches open by themselves.
                  key: ValueKey('${section.title}|$searching'),
                  initiallyExpanded: searching,
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(bottom: 12),
                  expandedCrossAxisAlignment: CrossAxisAlignment.start,
                  title: Text(section.title, style: theme.textTheme.titleMedium),
                  children: [for (final b in section.blocks) guideBlockWidget(context, b)],
                ),
            ],
          ],
        ),
      )),
    );
  }
}
