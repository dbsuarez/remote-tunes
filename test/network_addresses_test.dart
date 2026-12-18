import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/core/network_addresses.dart';

void main() {
  wifiTests();
  test('mobile data is left out, so the QR code has the Wi-Fi address', () {
    // A MediaTek phone (the Infinix) with mobile data on: ccmni comes first in the system's list.
    expect(lanAddresses([('ccmni1', '10.151.22.7'), ('wlan0', '192.168.1.40')]), ['192.168.1.40']);
    // Qualcomm, with the IPv4-over-IPv6 helper too.
    expect(lanAddresses([('rmnet_data0', '10.20.30.40'), ('v4-rmnet_data0', '192.0.0.4'), ('wlan0', '192.168.0.12')]), ['192.168.0.12']);
  });

  test('the carriers\' shared range is left out whatever the network is called', () {
    expect(lanAddresses([('eth9', '100.72.1.2'), ('wlan0', '192.168.1.5')]), ['192.168.1.5']);
    expect(lanAddresses([('eth9', '100.128.1.2')]), ['100.128.1.2'], reason: 'outside 100.64/10');
  });

  test('a VPN is left out', () {
    expect(lanAddresses([('tun0', '10.8.0.2'), ('wlan0', '192.168.1.5')]), ['192.168.1.5']);
  });

  test('Wi-Fi first, then the hotspot and Direct Connect, then the rest', () {
    expect(
      lanAddresses([('rndis0', '192.168.42.129'), ('p2p-wlan0-0', '192.168.49.1'), ('ap0', '192.168.43.1'), ('wlan0', '192.168.1.40')]),
      ['192.168.1.40', '192.168.43.1', '192.168.49.1', '192.168.42.129'],
    );
  });

  test('only mobile data: no address, so the app says it is not on a Wi-Fi network', () {
    expect(lanAddresses([('ccmni0', '10.1.2.3')]), isEmpty);
  });
}

void wifiTests() {
  test('onWifiFrom: Wi-Fi is wlan0; only the hotspot or mobile data is not', () {
    expect(onWifiFrom([('wlan0', '192.168.1.5'), ('rmnet0', '10.1.2.3')]), isTrue);
    expect(onWifiFrom([('rmnet0', '10.1.2.3')]), isFalse);
    expect(onWifiFrom([('ap0', '192.168.43.1'), ('ccmni1', '10.2.3.4')]), isFalse);
    expect(onWifiFrom([]), isFalse);
    expect(onWifiFrom([('eth0', '192.168.1.9')]), isTrue, reason: 'a cable is not mobile data either');
  });
}
