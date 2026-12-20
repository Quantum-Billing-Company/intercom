import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'protocol.dart';

/// Another device running the app on the local network.
class Peer {
  final String id;
  String name;
  String address;
  int port;
  int channel;
  String avatarTag;
  String os;
  bool busy;
  DateTime lastSeen;

  /// Added by hand with its address; asked directly instead of waiting for
  /// broadcasts, and kept while it answers.
  bool manual;

  /// The profile picture, once fetched for [avatarTag].
  Uint8List? avatar;
  String? _avatarFor;

  Peer({
    required this.id,
    required this.name,
    required this.address,
    required this.port,
    this.channel = 1,
    this.avatarTag = '',
    this.os = '',
    this.busy = false,
    this.manual = false,
    DateTime? lastSeen,
    this.avatar,
  }) : lastSeen = lastSeen ?? DateTime.now();

  String get url => 'http://${address.contains(':') ? '[$address]' : address}:$port';

  bool get needsAvatar => avatarTag.isNotEmpty && _avatarFor != avatarTag;

  void markAvatar(Uint8List? bytes) {
    avatar = bytes;
    _avatarFor = avatarTag;
  }

  /// Updates from a beacon; true when anything visible changed.
  bool update(Beacon b, String from) {
    final changed = name != b.name ||
        address != from ||
        port != b.port ||
        channel != b.channel ||
        avatarTag != b.avatar ||
        busy != b.busy;
    name = b.name;
    address = from;
    port = b.port;
    channel = b.channel;
    avatarTag = b.avatar;
    if (avatarTag.isEmpty) avatar = null;
    os = b.os;
    busy = b.busy;
    lastSeen = DateTime.now();
    return changed;
  }
}

/// The devices this one can see, kept up to date from discovery beacons,
/// signalling connections and devices added by address.
class PeerDirectory extends ChangeNotifier {
  final Map<String, Peer> _peers = {};
  final String Function() selfId;

  PeerDirectory({required this.selfId});

  /// The channel this device is on, so those on it are listed first.
  int Function()? myChannel;

  /// Those on this device's channel first, those in a call last, then by name.
  List<Peer> get peers {
    final ch = myChannel?.call();
    int rank(Peer p) => p.busy ? 2 : (ch == null || p.channel == ch ? 0 : 1);
    final l = _peers.values.toList()
      ..sort((a, b) {
        final r = rank(a).compareTo(rank(b));
        return r != 0 ? r : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    return l;
  }

  Peer? operator [](String id) => _peers[id];

  List<Peer> onChannel(int ch) => [
        for (final p in peers)
          if (p.channel == ch) p
      ];

  /// Adds or updates the device behind [b], seen at [from]. Returns the peer,
  /// or null for this device's own beacon.
  Peer? seen(Beacon b, String from, {bool manual = false}) {
    if (b.id == selfId()) return null;
    final p = _peers[b.id];
    if (p == null) {
      final n = Peer(
          id: b.id,
          name: b.name,
          address: from,
          port: b.port,
          channel: b.channel,
          avatarTag: b.avatar,
          os: b.os,
          busy: b.busy,
          manual: manual);
      _peers[b.id] = n;
      notifyListeners();
      return n;
    }
    if (manual) p.manual = true;
    if (p.update(b, from)) notifyListeners();
    return p;
  }

  /// Puts a peer in by hand (tests and screenshots).
  void put(Peer p) {
    _peers[p.id] = p;
    notifyListeners();
  }

  void remove(String id) {
    if (_peers.remove(id) != null) notifyListeners();
  }

  /// Drops devices not heard from for [timeout]. Devices added by hand get
  /// three times as long, as they are only asked every few seconds.
  void expire({Duration timeout = peerTimeout, DateTime? now}) {
    final t = now ?? DateTime.now();
    final gone = [
      for (final p in _peers.values)
        if (t.difference(p.lastSeen) > (p.manual ? timeout * 3 : timeout)) p.id
    ];
    if (gone.isEmpty) return;
    for (final id in gone) {
      _peers.remove(id);
    }
    notifyListeners();
  }

  void changed() => notifyListeners();

  void clear() {
    _peers.clear();
    notifyListeners();
  }
}

/// Finds other devices on the same Wi-Fi with UDP broadcasts: each device
/// sends a small beacon every [beaconEvery], and answers a new device's
/// first beacon straight away so lists fill in at once.
class Discovery {
  final PeerDirectory directory;
  final Beacon Function({bool ask}) beacon;

  /// Called for a peer whose picture should be fetched.
  final void Function(Peer p)? onAvatar;

  RawDatagramSocket? _socket;
  Timer? _timer;
  Timer? _manualTimer;
  final Set<String> _manualAddresses = {};
  List<InternetAddress> _targets = [InternetAddress('255.255.255.255')];
  bool get running => _socket != null;

  Discovery({required this.directory, required this.beacon, this.onAvatar});

  Future<void> start() async {
    if (_socket != null) return;
    try {
      _socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, discoveryPort, reuseAddress: true);
    } catch (_) {
      // Port taken (a second copy of the app): send only, still useful.
      _socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    }
    _socket!.broadcastEnabled = true;
    _socket!.listen(_onEvent);
    await _refreshTargets();
    _send(ask: true);
    _timer = Timer.periodic(beaconEvery, (t) {
      if (t.tick % 15 == 0) _refreshTargets();
      _send();
      directory.expire();
    });
    _manualTimer = Timer.periodic(const Duration(seconds: 5), (_) => _pollManual());
  }

  Future<void> stop() async {
    _timer?.cancel();
    _manualTimer?.cancel();
    _timer = null;
    _manualTimer = null;
    _socket?.close();
    _socket = null;
  }

  /// Sends a beacon now, e.g. after the name or channel changed.
  void announce() => _send();

  /// The limited broadcast address plus the subnet broadcast of each local
  /// IPv4 address (assuming a /24, the usual home and office Wi-Fi), as some
  /// routers and Windows only pass one of the two.
  Future<void> _refreshTargets() async {
    final t = <String>{'255.255.255.255'};
    try {
      for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
        for (final a in i.addresses) {
          if (a.isLoopback || a.isLinkLocal) continue;
          final parts = a.address.split('.');
          if (parts.length == 4) t.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
        }
      }
    } catch (_) {}
    _targets = [for (final a in t) InternetAddress(a)];
  }

  void _send({bool ask = false, InternetAddress? to}) {
    final s = _socket;
    if (s == null) return;
    final data = beacon(ask: ask).encode();
    for (final a in to == null ? _targets : [to]) {
      try {
        s.send(data, a, discoveryPort);
      } catch (_) {}
    }
  }

  void _onEvent(RawSocketEvent e) {
    if (e != RawSocketEvent.read) return;
    final d = _socket?.receive();
    if (d == null) return;
    final b = Beacon.decode(d.data);
    if (b == null) return;
    final known = directory[b.id] != null;
    final p = directory.seen(b, d.address.address);
    if (p == null) return;
    // A device that just started, or one we did not know, hears from us at once.
    if (b.ask || !known) _send(to: d.address);
    if (p.needsAvatar) onAvatar?.call(p);
  }

  /// Adds a device by its address (for networks that block broadcasts).
  /// Returns the peer, or null when nothing answered there.
  Future<Peer?> addByAddress(String input) async {
    final s = input.trim();
    if (s.isEmpty) return null;
    final hasPort = RegExp(r':\d+$').hasMatch(s) && !s.startsWith('[');
    final host = hasPort ? s.substring(0, s.lastIndexOf(':')) : s;
    final port = hasPort ? int.parse(s.substring(s.lastIndexOf(':') + 1)) : signalPort;
    final p = await _hello(host, port);
    if (p != null) {
      p.manual = true;
      _manualAddresses.add('$host:$port');
    }
    return p;
  }

  Future<Peer?> _hello(String host, int port) async {
    try {
      final r = await http.get(Uri.parse('http://$host:$port/hello')).timeout(const Duration(seconds: 3));
      if (r.statusCode != 200) return null;
      final b = Beacon.fromJson(jsonDecode(r.body) as Map<String, dynamic>);
      if (b == null) return null;
      final p = directory.seen(b, host, manual: true);
      if (p != null && p.needsAvatar) onAvatar?.call(p);
      return p;
    } catch (_) {
      return null;
    }
  }

  void _pollManual() {
    for (final a in _manualAddresses.toList()) {
      final i = a.lastIndexOf(':');
      _hello(a.substring(0, i), int.parse(a.substring(i + 1)));
    }
  }
}
