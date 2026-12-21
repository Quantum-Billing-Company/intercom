import 'package:flutter_test/flutter_test.dart';
import 'package:quantum_intercom/net/discovery.dart';
import 'package:quantum_intercom/net/netinfo.dart';
import 'package:quantum_intercom/net/protocol.dart';

void main() {
  PeerDirectory dir() => PeerDirectory(selfId: () => 'me');

  test('its own beacon never shows up', () {
    final d = dir();
    expect(d.seen(const Beacon(id: 'me', name: 'Me', port: 1), '10.0.0.2'), isNull);
    expect(d.peers, isEmpty);
  });

  test('devices are listed by name and updated from later beacons', () {
    final d = dir();
    var changes = 0;
    d.addListener(() => changes++);
    d.seen(const Beacon(id: 'b', name: 'Sara', port: 47820, channel: 2), '10.0.0.5');
    d.seen(const Beacon(id: 'a', name: 'omar', port: 47820), '10.0.0.4');
    expect(d.peers.map((p) => p.name), ['omar', 'Sara']);
    expect(changes, 2);
    // The same beacon again changes nothing visible.
    d.seen(const Beacon(id: 'b', name: 'Sara', port: 47820, channel: 2), '10.0.0.5');
    expect(changes, 2);
    d.seen(const Beacon(id: 'b', name: 'Sara', port: 47821, channel: 3, avatar: 't1'), '10.0.0.9');
    final p = d['b']!;
    expect(changes, 3);
    expect(p.url, 'http://10.0.0.9:47821');
    expect(p.channel, 3);
    expect(p.needsAvatar, isTrue);
    expect(d.onChannel(3).single.id, 'b');
    expect(d.onChannel(1).single.id, 'a');
  });

  test('a picture is fetched once per change', () {
    final d = dir();
    final p = d.seen(const Beacon(id: 'b', name: 'Sara', port: 1, avatar: 't1'), '10.0.0.5')!;
    expect(p.needsAvatar, isTrue);
    p.markAvatar(null);
    expect(p.needsAvatar, isFalse);
    d.seen(const Beacon(id: 'b', name: 'Sara', port: 1, avatar: 't2'), '10.0.0.5');
    expect(p.needsAvatar, isTrue);
    d.seen(const Beacon(id: 'b', name: 'Sara', port: 1), '10.0.0.5');
    expect(p.needsAvatar, isFalse, reason: 'no picture, nothing to fetch');
  });

  test('devices that went quiet are dropped, those added by hand later', () {
    final d = dir();
    d.seen(const Beacon(id: 'a', name: 'A', port: 1), '10.0.0.4');
    d.seen(const Beacon(id: 'm', name: 'M', port: 1), '10.0.0.6', manual: true);
    final t = DateTime.now();
    d.expire(now: t.add(const Duration(seconds: 5)));
    expect(d.peers.length, 2);
    d.expire(now: t.add(peerTimeout + const Duration(seconds: 1)));
    expect(d.peers.map((p) => p.id), ['m']);
    d.expire(now: t.add(peerTimeout * 3 + const Duration(seconds: 1)));
    expect(d.peers, isEmpty);
  });

  test('my channel first, people in a call last', () {
    final d = dir()..myChannel = () => 2;
    d.seen(const Beacon(id: 'a', name: 'Adam', port: 1, channel: 1), '10.0.0.1');
    d.seen(const Beacon(id: 'b', name: 'Bilal', port: 1, channel: 2, busy: true), '10.0.0.2');
    d.seen(const Beacon(id: 'z', name: 'Zaid', port: 1, channel: 2), '10.0.0.3');
    expect(d.peers.map((p) => p.name), ['Zaid', 'Adam', 'Bilal']);
  });

  test('a device that moves to another address is followed there', () {
    final d = dir();
    final t = DateTime(2026, 12, 21, 10);
    d.seen(const Beacon(id: 'b', name: 'Sara', port: 47820), '192.168.1.5', now: t);
    expect(d['b']!.url, 'http://192.168.1.5:47820');
    d.seen(const Beacon(id: 'b', name: 'Sara', port: 47820), '192.168.43.7', now: t.add(const Duration(seconds: 2)));
    expect(d['b']!.address, '192.168.43.7');
    // The old address is dropped once it has gone quiet.
    d.seen(const Beacon(id: 'b', name: 'Sara', port: 47820), '192.168.43.7', now: t.add(peerTimeout * 2));
    expect(d['b']!.addresses.keys, ['192.168.43.7']);
  });

  test('a device on two networks keeps both, and the one that worked first', () {
    final d = dir();
    final t = DateTime(2026, 12, 21, 10);
    final p = d.seen(const Beacon(id: 'b', name: 'Sara', port: 9, ips: ['192.168.1.5', '192.168.43.1']), '192.168.1.5',
        now: t)!;
    expect(p.candidates, ['192.168.1.5', '192.168.43.1']);
    expect(p.urls.last, 'http://192.168.43.1:9');
    // Its beacon arrives on the other network too: that is newest now ...
    d.seen(const Beacon(id: 'b', name: 'Sara', port: 9, ips: ['192.168.1.5', '192.168.43.1']), '192.168.43.1',
        now: t.add(const Duration(seconds: 1)));
    expect(p.address, '192.168.43.1');
    // ... but once a connection worked on one, it stays on that one.
    p.worked('http://192.168.1.5:9');
    d.seen(const Beacon(id: 'b', name: 'Sara', port: 9, ips: ['192.168.1.5', '192.168.43.1']), '192.168.43.1',
        now: t.add(const Duration(seconds: 3)));
    expect(p.address, '192.168.1.5');
    // When it leaves that network, the other one takes over.
    d.seen(const Beacon(id: 'b', name: 'Sara', port: 9, ips: ['192.168.43.1']), '192.168.43.1',
        now: t.add(peerTimeout * 2));
    expect(p.address, '192.168.43.1');
    expect(p.addresses.keys, ['192.168.43.1']);
  });

  test('broadcasts go to every network this device is on', () {
    final t = Discovery.targetsFor(const [
      LocalAddress(name: 'wlan0', ip: '192.168.1.20'),
      LocalAddress(name: 'ap0', ip: '172.20.10.1', prefix: 28, known: true),
    ]).map((a) => a.address);
    expect(t, ['255.255.255.255', '192.168.1.255', '172.20.10.15']);
  });

  test('addresses typed by hand are understood', () {
    expect(Discovery.parseAddress(' 192.168.1.20 '), ('192.168.1.20', signalPort));
    expect(Discovery.parseAddress('192.168.1.20:47822'), ('192.168.1.20', 47822));
    expect(Discovery.parseAddress('http://10.0.0.4:47820/'), ('10.0.0.4', 47820));
    expect(Discovery.parseAddress(''), isNull);
    expect(Discovery.parseAddress('1.2.3.4:99999'), isNull);
    expect(Discovery.parseAddress('a b'), isNull);
  });

  test('IPv6 addresses get brackets in the URL', () {
    final p = Peer(id: 'x', name: 'X', address: 'fe80::1', port: 5);
    expect(p.url, 'http://[fe80::1]:5');
  });
}
