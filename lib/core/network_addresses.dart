import 'dart:io';

/// This device's IPv4 addresses on the networks it is on (not its own loopback), for telling other devices where to connect.
Future<List<String>> localIpv4Addresses() async {
  try {
    final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4, includeLoopback: false);
    return [
      for (final i in interfaces)
        for (final a in i.addresses)
          if (!a.isLinkLocal) a.address,
    ];
  } catch (_) {
    return const [];
  }
}
