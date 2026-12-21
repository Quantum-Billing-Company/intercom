import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:quantum_intercom/net/discovery.dart';
import 'package:quantum_intercom/net/protocol.dart';
import 'package:quantum_intercom/net/signal.dart';

void main() {
  late SignalHub a, b;
  Uint8List? picture;
  final hellos = <String>[];
  final connectedTo = <String>[];

  setUp(() async {
    hellos.clear();
    picture = null;
    connectedTo.clear();
    a = SignalHub(
      me: () => Beacon(id: 'aaa', name: 'Huda', port: a.port, channel: 2),
      avatar: () => null,
      onConnected: (id, url) => connectedTo.add('$id $url'),
    );
    b = SignalHub(
      me: () => Beacon(id: 'bbb', name: 'Omar', port: b.port),
      avatar: () => picture,
      onHello: (beacon, address) => hellos.add('${beacon.id}@$address ch${beacon.channel}'),
    );
    await a.start(first: 0, bind: InternetAddress.loopbackIPv4);
    await b.start(first: 0, bind: InternetAddress.loopbackIPv4);
  });

  tearDown(() async {
    await a.stop();
    await b.stop();
  });

  test('says who it is at /hello and serves the picture', () async {
    final r = await http.get(Uri.parse('http://127.0.0.1:${b.port}/hello'));
    final beacon = Beacon.fromJson(jsonDecode(r.body) as Map<String, dynamic>)!;
    expect(beacon.id, 'bbb');
    expect(beacon.name, 'Omar');
    expect((await http.get(Uri.parse('http://127.0.0.1:${b.port}/avatar'))).statusCode, 404);
    picture = Uint8List.fromList([1, 2, 3]);
    final pic = await http.get(Uri.parse('http://127.0.0.1:${b.port}/avatar'));
    expect(pic.statusCode, 200);
    expect(pic.bodyBytes, [1, 2, 3]);
    expect((await http.get(Uri.parse('http://127.0.0.1:${b.port}/nothing'))).statusCode, 404);
  });

  test('messages go both ways over one connection', () async {
    final atB = <Signal>[];
    final atA = <Signal>[];
    b.messages.listen(atB.add);
    a.messages.listen(atA.add);
    expect(await a.send('bbb', ['http://127.0.0.1:${b.port}'], {'t': Msg.call, 'cid': 'c1', 'video': true}), isTrue);
    await _until(() => atB.isNotEmpty);
    expect(atB.single.from, 'aaa');
    expect(atB.single.type, Msg.call);
    expect(atB.single.data['video'], isTrue);
    expect(hellos.single, 'aaa@127.0.0.1 ch2', reason: 'the caller introduced itself first');
    expect(b.connected('aaa'), isTrue);
    // B answers on the connection A opened, without a URL of its own.
    expect(await b.send('aaa', ['http://127.0.0.1:1'], {'t': Msg.accept, 'cid': 'c1'}), isTrue);
    await _until(() => atA.isNotEmpty);
    expect(atA.single.from, 'bbb');
    expect(atA.single.type, Msg.accept);
  });

  test('a device on two addresses is reached on the one that answers', () async {
    final atB = <Signal>[];
    b.messages.listen(atB.add);
    final ok = await a.send('bbb', ['http://127.0.0.1:1', 'http://127.0.0.1:${b.port}'], {'t': Msg.call, 'cid': 'x'});
    expect(ok, isTrue);
    await _until(() => atB.isNotEmpty);
    expect(connectedTo, ['bbb http://127.0.0.1:${b.port}']);
  });

  test('a connection to an address the device no longer has is replaced', () async {
    final atB = <Signal>[];
    b.messages.listen(atB.add);
    await a.send('bbb', ['http://127.0.0.1:${b.port}'], {'t': Msg.call, 'cid': '1'});
    await _until(() => atB.length == 1);
    // Now it is known at another address: the old connection is not reused.
    await a.send('bbb', ['http://localhost:${b.port}'], {'t': Msg.call, 'cid': '2'});
    await _until(() => atB.length == 2);
    expect(connectedTo, ['bbb http://127.0.0.1:${b.port}', 'bbb http://localhost:${b.port}']);
    // The same address again keeps the connection.
    await a.send('bbb', ['http://localhost:${b.port}'], {'t': Msg.call, 'cid': '3'});
    await _until(() => atB.length == 3);
    expect(connectedTo.length, 2);
  });

  group('adding by address', () {
    Discovery disc() => Discovery(
          directory: PeerDirectory(selfId: () => 'aaa'),
          beacon: ({bool ask = false}) => const Beacon(id: 'aaa', name: 'Huda', port: 1),
          addresses: () async => const [],
        );

    test('finds the device and says why when it can\'t', () async {
      final d = disc();
      final (ok, p) = await d.addByAddress('127.0.0.1:${b.port}');
      expect(ok, AddResult.added);
      expect(p!.name, 'Omar');
      expect(d.directory['bbb']!.manual, isTrue);

      // Nothing listens on that port: the device is there but the app isn't.
      final free = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = free.port;
      await free.close();
      expect((await d.addByAddress('127.0.0.1:$port')).$1, AddResult.refused);

      // Something else answers.
      final other = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      other.listen((r) => r.response
        ..write('<html>router</html>')
        ..close());
      expect((await d.addByAddress('127.0.0.1:${other.port}')).$1, AddResult.notApp);
      await other.close(force: true);

      expect((await d.addByAddress('not an address')).$1, AddResult.badAddress);
    });
  });

  test('an unreachable device returns false', () async {
    expect(await a.send('zzz', ['http://127.0.0.1:1'], {'t': Msg.call}), isFalse);
  });

  test('a WebSocket without an id is refused', () async {
    await expectLater(WebSocket.connect('ws://127.0.0.1:${b.port}/ws'), throwsA(anything));
  });
}

Future<void> _until(bool Function() ok) async {
  for (var i = 0; i < 100 && !ok(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  expect(ok(), isTrue);
}
