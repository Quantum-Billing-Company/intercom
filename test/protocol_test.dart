import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:quantum_intercom/net/protocol.dart';

void main() {
  test('a beacon survives the trip', () {
    const b = Beacon(id: 'abc123', name: 'Omar', port: 47820, channel: 5, avatar: 'k1', os: 'android', busy: true);
    final back = Beacon.decode(b.encode())!;
    expect(back.id, 'abc123');
    expect(back.name, 'Omar');
    expect(back.port, 47820);
    expect(back.channel, 5);
    expect(back.avatar, 'k1');
    expect(back.os, 'android');
    expect(back.busy, isTrue);
    expect(back.ask, isFalse);
  });

  test('Arabic names come through', () {
    const b = Beacon(id: 'x1', name: 'هدى الحربي', port: 1);
    expect(Beacon.decode(b.encode())!.name, 'هدى الحربي');
  });

  test('anything that is not our beacon is ignored', () {
    List<int> j(Object o) => utf8.encode(jsonEncode(o));
    expect(Beacon.decode(utf8.encode('hello')), isNull);
    expect(Beacon.decode(j({'app': 'other', 'id': 'a', 'port': 1})), isNull);
    expect(Beacon.decode(j({'app': appTag, 'id': '', 'port': 1})), isNull);
    expect(Beacon.decode(j({'app': appTag, 'id': 'a', 'port': 0})), isNull);
    expect(Beacon.decode(j({'app': appTag, 'id': 'a', 'port': 70000})), isNull);
    expect(Beacon.decode(j({'app': appTag, 'id': 'a', 'port': '80'})), isNull);
    expect(Beacon.decode(j([1, 2])), isNull);
    expect(Beacon.decode(List.filled(5000, 32)), isNull);
  });

  test('odd values are made safe', () {
    final b = Beacon.fromJson({'app': appTag, 'id': 'a', 'port': 9, 'ch': 99, 'name': 'x' * 200, 'av': 5})!;
    expect(b.channel, 1);
    expect(b.name.length, 60);
    expect(b.avatar, '');
    final emoji = Beacon.fromJson({'app': appTag, 'id': 'a', 'port': 9, 'name': '${'a' * 59}😀'})!;
    expect(emoji.name.length, 59, reason: 'an emoji is not cut in half');
  });

  test('channels run from 1 to $channelCount', () {
    for (final ch in [1, channelCount]) {
      expect(Beacon.fromJson({'app': appTag, 'id': 'a', 'port': 9, 'ch': ch})!.channel, ch);
    }
    expect(Beacon.fromJson({'app': appTag, 'id': 'a', 'port': 9, 'ch': 0})!.channel, 1);
  });
}
