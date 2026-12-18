import 'dart:io';

/// This device's IPv4 addresses on the local networks it is on, for telling other devices where to connect: Wi-Fi first,
/// then the phone's own hotspot or Direct Connect network, then the rest. Mobile data and a VPN are left out: a guest's
/// phone can never reach the phone through them, and with mobile data on its address used to come first in the QR code.
Future<List<String>> localIpv4Addresses() async {
  try {
    final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4, includeLoopback: false);
    return lanAddresses([
      for (final i in interfaces)
        for (final a in i.addresses)
          if (!a.isLinkLocal) (i.name, a.address),
    ]);
  } catch (_) {
    return const [];
  }
}

/// Network names that are mobile data (rmnet: Qualcomm, ccmni: MediaTek, and the others makers use), a VPN or
/// something else no guest can reach.
final _unreachable = RegExp(r'^(rmnet|r_rmnet|ccmni|cc2mni|ccemni|ccinet|pdp|clat|v4-|wwan|seth|sipa|ppp|tun|ipsec|ims|dummy|lo)', caseSensitive: false);

/// Wi-Fi (wlan0), then the phone's hotspot (ap0, swlan0, wlan1…) and Direct Connect (p2p…), then the rest (USB, cable).
int _rank(String name) {
  final n = name.toLowerCase();
  if (n == 'wlan0') return 0;
  if (n.startsWith('wlan') || n.startsWith('swlan') || n.startsWith('ap') || n.startsWith('softap')) return 1;
  if (n.startsWith('p2p')) return 2;
  return 3;
}

/// [found] is (network name, address) as the system lists them; the ones another device on the network can reach, best first.
List<String> lanAddresses(List<(String, String)> found) {
  final kept = [
    for (final (name, address) in found)
      if (!_unreachable.hasMatch(name) && !_carrierShared(address)) (name, address),
  ];
  // A stable sort: two of the same kind keep the system's order.
  final ranked = [for (var i = 0; i < kept.length; i++) (i, kept[i])]
    ..sort((a, b) {
      final r = _rank(a.$2.$1).compareTo(_rank(b.$2.$1));
      return r != 0 ? r : a.$1.compareTo(b.$1);
    });
  return [for (final (_, (_, address)) in ranked) address];
}

/// 100.64.0.0/10 is the carriers' own shared range (mobile data), never a home or party network.
bool _carrierShared(String address) {
  final parts = address.split('.');
  if (parts.length != 4) return false;
  final a = int.tryParse(parts[0]), b = int.tryParse(parts[1]);
  return a == 100 && b != null && b >= 64 && b <= 127;
}

/// Not on mobile data: the phone's Wi-Fi (wlan0) or a cable (eth…) has an address. Its own hotspot alone (ap0, wlan1…) is not:
/// its internet is mobile data.
bool onWifiFrom(List<(String, String)> found) => found.any((e) {
      final n = e.$1.toLowerCase();
      return (n == 'wlan0' || n.startsWith('eth')) && e.$2.isNotEmpty;
    });

Future<bool> onWifi() async {
  try {
    final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4, includeLoopback: false);
    return onWifiFrom([
      for (final i in interfaces)
        for (final a in i.addresses)
          if (!a.isLinkLocal) (i.name, a.address),
    ]);
  } catch (_) {
    return false;
  }
}
