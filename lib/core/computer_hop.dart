/// The jump from the web page on the internet to the one a phone serves, so the sound can be had on this
/// computer without typing anything. Everything travels after the `#`, which is never sent to a server.
library;

class ComputerHop {
  const ComputerHop({required this.code, this.back, this.play});

  /// The six digits the phone asks for.
  final String code;

  /// Where the jump came from, to go back to.
  final String? back;

  /// The choice made before jumping (a `PlayChoice` code).
  final String? play;

  static const _prefix = '/hop?';

  /// The address to open for the phone at [address] (`http://192.168.1.5:8737`).
  String linkTo(String address) => '$address/#$_prefix${Uri(queryParameters: {'c': code, if (back != null) 'b': back!, if (play != null) 'm': play!}).query}';

  static ComputerHop? fromFragment(String fragment) {
    if (!fragment.startsWith(_prefix)) return null;
    try {
      final q = Uri.splitQueryString(fragment.substring(_prefix.length));
      final code = q['c'] ?? '';
      if (!RegExp(r'^\d{6}$').hasMatch(code)) return null;
      // Only a secure web address is gone back to.
      final back = Uri.tryParse(q['b'] ?? '');
      return ComputerHop(code: code, back: back != null && back.scheme == 'https' && back.host.isNotEmpty ? back.toString() : null, play: q['m']);
    } catch (_) {
      return null;
    }
  }
}
