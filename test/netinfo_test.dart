import 'package:flutter_test/flutter_test.dart';
import 'package:quantum_intercom/net/netinfo.dart';

void main() {
  test('broadcast addresses follow the real network size', () {
    expect(broadcastOf('192.168.1.20', 24), '192.168.1.255');
    expect(broadcastOf('10.0.0.7', 22), '10.0.3.255');
    expect(broadcastOf('172.20.10.2', 28), '172.20.10.15');
    expect(broadcastOf('10.1.2.3', 16), '10.1.255.255');
    expect(broadcastOf('bad', 24), '255.255.255.255');
  });

  test('every other address on a network is asked, big networks around this device only', () {
    final s24 = sweepHosts('192.168.43.1', 24);
    expect(s24.length, 253);
    expect(s24, isNot(contains('192.168.43.1')));
    expect(s24, contains('192.168.43.254'));
    expect(s24, isNot(contains('192.168.43.255')));
    expect(sweepHosts('10.0.0.7', 22).length, 1021);
    final s16 = sweepHosts('10.5.9.40', 16);
    expect(s16.length, 253, reason: 'a /16 is asked only in this device\'s /24');
    expect(s16.every((h) => h.startsWith('10.5.9.')), isTrue);
    expect(sweepHosts('172.20.10.2', 28).length, 13);
  });

  test('two networks at once are both kept, mobile data and VPNs are not', () async {
    final l = await localAddresses(
        native: () async => [
              {'name': 'wlan0', 'ip': '192.168.1.20', 'prefix': 24, 'broadcast': '192.168.1.255'},
              {'name': 'ap0', 'ip': '192.168.43.1', 'prefix': 24, 'broadcast': '192.168.43.255'},
              {'name': 'rmnet_data0', 'ip': '10.120.4.9', 'prefix': 30},
              {'name': 'tun0', 'ip': '10.8.0.2', 'prefix': 24},
              {'name': 'wlan1', 'ip': '100.70.1.2', 'prefix': 10},
              {'name': 'lo', 'ip': '127.0.0.1', 'prefix': 8},
            ]);
    expect(l.map((a) => a.ip), ['192.168.1.20', '192.168.43.1']);
    expect(l.map((a) => a.broadcast), ['192.168.1.255', '192.168.43.255']);
    expect(l.first.known, isTrue);
  });

  test('addresses compare by address and size', () {
    expect(const LocalAddress(name: 'a', ip: '1.2.3.4'), const LocalAddress(name: 'b', ip: '1.2.3.4'));
    expect(const LocalAddress(name: 'a', ip: '1.2.3.4', prefix: 22) == const LocalAddress(name: 'a', ip: '1.2.3.4'),
        isFalse);
    expect(sameNetwork('192.168.1.2', '192.168.1.200', 24), isTrue);
    expect(sameNetwork('192.168.1.2', '192.168.2.2', 24), isFalse);
  });
}
