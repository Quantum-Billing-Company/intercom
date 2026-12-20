import 'package:flutter_test/flutter_test.dart';
import 'package:quantum_intercom/net/discovery.dart';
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

  test('IPv6 addresses get brackets in the URL', () {
    final p = Peer(id: 'x', name: 'X', address: 'fe80::1', port: 5);
    expect(p.url, 'http://[fe80::1]:5');
  });
}
