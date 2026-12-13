/// The admin of the party phone: for friends who may sing but not touch the rest of the app. There is no button for it: on the
/// party's keypad, 000000 and Play (no song has that number) asks for the admin password (chosen the first time; only a
/// salted hash of it is kept on this phone). Inside:
/// - **Karaoke only**: however the app is opened it goes to the party, and its settings ask for the password.
/// - **Ending the party needs the password** (off at first): with Karaoke only, End Session (and Back) ask for it too.
/// - **Hide the other icons**: the RemoteTunes and Ambience icons leave the home screen and the app drawer (the Party icon stays).
library;

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PartyAdmin {
  PartyAdmin._();

  /// Typed on the party's keypad, then Play: the way in.
  static const code = '000000';

  static const _hashKey = 'admin_hash', _saltKey = 'admin_salt', kioskKey = 'admin_kiosk', _hideKey = 'admin_hide_icons', _endKey = 'admin_end_password';

  /// Karaoke only is on (read at start: see [load]).
  static bool kiosk = false;

  /// The other icons are hidden.
  static bool iconsHidden = false;

  /// With Karaoke only: ending the party asks for the password (off at first).
  static bool endNeedsPassword = false;

  /// Ending the party asks for the password now.
  static bool get guardsEnd => kiosk && endNeedsPassword;

  static const _icons = MethodChannel('remotetunes/icons');

  /// Hides or shows the other icons (a test puts its own here).
  static Future<void> Function(bool hidden) setIconsHidden = (hidden) async {
    try {
      await _icons.invokeMethod<bool>('setHidden', {'hidden': hidden});
    } catch (_) {}
  };

  /// Asks Android to put an icon on the home screen ('app', 'ambience' or 'party'). False: this phone cannot (a test puts its own
  /// here).
  static Future<bool> Function(String which) pinIcon = (which) async {
    try {
      return await _icons.invokeMethod<bool>('pin', {'which': which}) ?? false;
    } catch (_) {
      return false;
    }
  };

  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      kiosk = p.getBool(kioskKey) ?? false;
      iconsHidden = p.getBool(_hideKey) ?? false;
      endNeedsPassword = p.getBool(_endKey) ?? false;
    } catch (_) {}
  }

  static Future<bool> hasPassword() async {
    try {
      return (await SharedPreferences.getInstance()).getString(_hashKey) != null;
    } catch (_) {
      return false;
    }
  }

  static String _hash(String salt, String password) => sha256.convert(utf8.encode('$salt:$password')).toString();

  static Future<void> setPassword(String password) async {
    final r = Random.secure();
    final salt = base64Url.encode([for (var i = 0; i < 16; i++) r.nextInt(256)]);
    final p = await SharedPreferences.getInstance();
    await p.setString(_saltKey, salt);
    await p.setString(_hashKey, _hash(salt, password));
  }

  static Future<bool> check(String password) async {
    try {
      final p = await SharedPreferences.getInstance();
      final salt = p.getString(_saltKey), hash = p.getString(_hashKey);
      return salt != null && hash != null && _hash(salt, password) == hash;
    } catch (_) {
      return false;
    }
  }

  static Future<void> setKiosk(bool on) async {
    kiosk = on;
    try {
      await (await SharedPreferences.getInstance()).setBool(kioskKey, on);
    } catch (_) {}
  }

  static Future<void> setEndNeedsPassword(bool on) async {
    endNeedsPassword = on;
    try {
      await (await SharedPreferences.getInstance()).setBool(_endKey, on);
    } catch (_) {}
  }

  static Future<void> setHidden(bool hidden) async {
    iconsHidden = hidden;
    await setIconsHidden(hidden);
    try {
      await (await SharedPreferences.getInstance()).setBool(_hideKey, hidden);
    } catch (_) {}
  }
}

/// Asks for the admin password (the first time: has one chosen, twice). True when it is right.
Future<bool> askAdminPassword(BuildContext context, {String why = 'Admin'}) async {
  final first = !await PartyAdmin.hasPassword();
  if (!context.mounted) return false;
  final ok = await showDialog<bool>(context: context, builder: (_) => _PasswordDialog(choose: first, why: why));
  return ok == true;
}

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({required this.choose, required this.why});

  /// No password yet: one is chosen.
  final bool choose;
  final String why;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _one = TextEditingController(), _two = TextEditingController();
  String? _problem;
  bool _busy = false;

  Future<void> _ok() async {
    final a = _one.text;
    if (a.isEmpty) return setState(() => _problem = 'Type the password.');
    setState(() => _busy = true);
    if (widget.choose) {
      if (a.length < 4) {
        return setState(() {
          _busy = false;
          _problem = 'At least 4 letters or numbers.';
        });
      }
      if (a != _two.text) {
        return setState(() {
          _busy = false;
          _problem = 'The two are not the same.';
        });
      }
      await PartyAdmin.setPassword(a);
    } else if (!await PartyAdmin.check(a)) {
      if (!mounted) return;
      _one.clear();
      return setState(() {
        _busy = false;
        _problem = 'That is not the password.';
      });
    }
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.choose ? 'Choose the admin password' : widget.why),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.choose) const Text('It is asked to open the admin, and to leave the party when Karaoke only is on. Keep it somewhere safe: forgotten, only clearing the app\'s data takes it away.'),
            TextField(
              key: const Key('admin-password'),
              controller: _one,
              obscureText: true,
              autofocus: true,
              decoration: InputDecoration(labelText: 'Password', errorText: widget.choose ? null : _problem),
              onSubmitted: (_) => widget.choose ? null : _ok(),
            ),
            if (widget.choose)
              TextField(
                key: const Key('admin-password-again'),
                controller: _two,
                obscureText: true,
                decoration: InputDecoration(labelText: 'The same again', errorText: _problem),
                onSubmitted: (_) => _ok(),
              ),
          ],
        ),
        actions: [
          TextButton(key: const Key('admin-cancel'), onPressed: () => Navigator.pop(context, false), child: const Text('CANCEL')),
          FilledButton(key: const Key('admin-ok'), onPressed: _busy ? null : _ok, child: const Text('OK')),
        ],
      );
}

/// The admin, after the password.
Future<void> showPartyAdmin(BuildContext context) async {
  if (!await askAdminPassword(context) || !context.mounted) return;
  await showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (_) => const _AdminSheet());
}

class _AdminSheet extends StatefulWidget {
  const _AdminSheet();

  @override
  State<_AdminSheet> createState() => _AdminSheetState();
}

class _AdminSheetState extends State<_AdminSheet> {
  Future<void> _pin() async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final which = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Which icon?'),
        children: [
          for (final (key, name, icon) in const [('app', 'RemoteTunes', Icons.music_note_rounded), ('ambience', 'Ambience', Icons.waves_rounded), ('party', 'Party', Icons.celebration_rounded)])
            SimpleDialogOption(
              key: Key('admin-pin-$key'),
              onPressed: () => Navigator.pop(ctx, key),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              child: Row(children: [Icon(icon), const SizedBox(width: 16), Text(name)]),
            ),
        ],
      ),
    );
    if (which == null) return;
    final asked = await PartyAdmin.pinIcon(which);
    messenger?.showSnackBar(SnackBar(
      content: Text(asked ? 'Android asks to add it: tap Add.' : 'This home screen cannot take it from here. Hold the app in the app list and drag it.'),
    ));
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ListTile(title: Text('Admin', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
              SwitchListTile(
                key: const Key('admin-kiosk'),
                title: const Text('Karaoke only'),
                subtitle: const Text('However the app is opened, it goes to the party. Its settings ask for the password.'),
                value: PartyAdmin.kiosk,
                onChanged: (v) async {
                  await PartyAdmin.setKiosk(v);
                  if (mounted) setState(() {});
                },
              ),
              if (PartyAdmin.kiosk)
                SwitchListTile(
                  key: const Key('admin-end'),
                  title: const Text('Ending the party needs the password'),
                  subtitle: const Text('End Session (and Back) ask for it too. Off: anyone can end the party, which closes the app.'),
                  value: PartyAdmin.endNeedsPassword,
                  onChanged: (v) async {
                    await PartyAdmin.setEndNeedsPassword(v);
                    if (mounted) setState(() {});
                  },
                ),
              SwitchListTile(
                key: const Key('admin-hide'),
                title: const Text('Hide the other icons'),
                subtitle: const Text('The RemoteTunes and Ambience icons leave the home screen and the app list. The Party icon stays. Turn this off to bring them back (re-add them to the home screen from the app list).'),
                value: PartyAdmin.iconsHidden,
                onChanged: (v) async {
                  await PartyAdmin.setHidden(v);
                  if (mounted) setState(() {});
                },
              ),
              if (!PartyAdmin.iconsHidden)
                ListTile(
                  key: const Key('admin-pin'),
                  leading: const Icon(Icons.add_to_home_screen_rounded),
                  title: const Text('Put an icon on the home screen'),
                  subtitle: const Text('RemoteTunes, Ambience or Party.'),
                  onTap: _pin,
                ),
              ListTile(
                key: const Key('admin-change'),
                leading: const Icon(Icons.password_rounded),
                title: const Text('Change the password'),
                onTap: () async {
                  final messenger = ScaffoldMessenger.maybeOf(context);
                  final changed = await showDialog<bool>(context: context, builder: (_) => const _PasswordDialog(choose: true, why: 'Admin'));
                  if (changed == true) messenger?.showSnackBar(const SnackBar(content: Text('The admin password was changed.')));
                },
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Text('The way back here: on the party\'s keypad, 000000 and Play.'),
              ),
            ],
          ),
        ),
      );
}
