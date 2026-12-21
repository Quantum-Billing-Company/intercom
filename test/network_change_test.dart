import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quantum_intercom/net/discovery.dart';
import 'package:quantum_intercom/net/netinfo.dart';
import 'package:quantum_intercom/net/protocol.dart';
import 'package:quantum_intercom/net/signal.dart';

void main() {
  late List<LocalAddress> nets;
  late List<String> extra;
  late Discovery d;
  late List<List<String>> told;
  var reopened = 0;

  setUp(() {
    nets = const [LocalAddress(name: 'wlan0', ip: '192.168.1.20')];
    extra = [];
    told = [];
    reopened = 0;
    d = Discovery(
      directory: PeerDirectory(selfId: () => 'me'),
      beacon: ({bool ask = false}) => Beacon(id: 'me', name: 'Tariq', port: 1, ask: ask),
      addresses: () async => nets,
      onNetwork: (l) => told.add([for (final a in l) a.ip]),
      onReopen: () => reopened++,
      extra: () => extra,
    );
  });

  tearDown(() => d.stop());

  test('a new network is searched without restarting the app', () async {
    await d.start();
    expect(d.sweepList(), contains('192.168.1.7'));
    expect(reopened, 0);

    // The phone moves to another Wi-Fi.
    nets = const [LocalAddress(name: 'wlan0', ip: '10.0.0.5')];
    await d.networkChanged();
    expect(told.last, ['10.0.0.5']);
    expect(reopened, 1, reason: 'sockets on the old network are opened again');
    expect(d.sweepList(), contains('10.0.0.9'));
    expect(d.sweepList(), isNot(contains('192.168.1.7')));
    expect(Discovery.targetsFor(d.local).map((a) => a.address), contains('10.0.0.255'));

    // Nothing changed: nothing is reopened.
    await d.networkChanged();
    expect(reopened, 1);

    // Android moved to another network with the same address.
    await d.networkChanged(network: '101');
    await d.networkChanged(network: '202');
    expect(reopened, 3);
    await d.networkChanged(network: '202');
    expect(reopened, 3);
  });

  test('ranges added by hand and subnets where devices answered are searched too', () async {
    await d.start();
    extra = ['192.168.5.0/24', '10.9.9.9'];
    final list = d.sweepList();
    expect(list, contains('192.168.5.77'));
    expect(list, contains('10.9.9.9'));
    expect(list, isNot(contains('192.168.1.20')), reason: 'not this device itself');

    d.learnSubnet('192.168.1.40');
    expect(d.learnedSubnets, isEmpty, reason: 'its own network is already searched');
    d.learnSubnet('172.16.3.8');
    expect(d.learnedSubnets, {'172.16.3.0/24'});
    expect(d.sweepList(), contains('172.16.3.200'));
  });

  test('a device on another subnet is listed, and the rest of its subnet searched', () async {
    await d.start();
    final s = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    s.send(const Beacon(id: 'omar', name: 'Omar', port: 47820, seen: ['127.0.0.9']).encode(),
        InternetAddress.loopbackIPv4, discoveryPort);
    for (var i = 0; i < 50 && d.directory['omar'] == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    s.close();
    expect(d.directory['omar']!.address, '127.0.0.1');
    expect(d.learnedSubnets, {'127.0.0.0/24'});
    expect(d.isLocal('127.0.0.1'), isFalse);
  });

  test('beacons carry the devices this one knows', () {
    final b = Beacon.decode(const Beacon(id: 'a', name: 'A', port: 1, seen: ['10.0.0.2', 'bad', '10.0.0.3']).encode());
    expect(b!.seen, ['10.0.0.2', '10.0.0.3']);
  });

  test('the signalling server listens again on the same port after a network change', () async {
    final hub = SignalHub(me: () => const Beacon(id: 'me', name: 'Tariq', port: 1), avatar: () => null);
    await hub.start(first: 0);
    final port = hub.port;
    await hub.restart();
    expect(hub.port, port);
    final c = HttpClient();
    final res = await (await c.getUrl(Uri.parse('http://127.0.0.1:$port/hello'))).close();
    expect(res.statusCode, 200);
    c.close(force: true);
    await hub.stop();
  });
}
