import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'netinfo.dart';
import 'protocol.dart';

/// Another device running the app on the local network.
class Peer {
  final String id;
  String name;
  int port;
  int channel;
  String avatarTag;
  String os;
  bool busy;
  DateTime lastSeen;

  /// Every address the device was heard from or said it has, with when.
  /// A device on two networks (Wi-Fi and its own hotspot, say) has two, and
  /// one that moved to another network gets its new one here.
  final Map<String, DateTime> addresses = {};

  /// The address the last connection worked on, kept while it is still heard.
  String? _working;

  /// Added by hand with its address; asked directly instead of waiting for
  /// broadcasts, and kept while it answers.
  bool manual;

  /// The profile picture, once fetched for [avatarTag].
  Uint8List? avatar;
  String? _avatarFor;

  Peer({
    required this.id,
    required this.name,
    required String address,
    required this.port,
    this.channel = 1,
    this.avatarTag = '',
    this.os = '',
    this.busy = false,
    this.manual = false,
    DateTime? lastSeen,
    this.avatar,
  }) : lastSeen = lastSeen ?? DateTime.now() {
    addresses[address] = this.lastSeen;
  }

  /// The address to use now: the one that worked last while it is still
  /// heard from, otherwise the one heard from most recently.
  String get address {
    final w = _working;
    if (w != null) {
      final t = addresses[w];
      if (t != null && lastSeen.difference(t) <= peerTimeout) return w;
    }
    return _byRecent().first;
  }

  List<String> _byRecent() {
    final l = addresses.keys.toList()..sort((a, b) => addresses[b]!.compareTo(addresses[a]!));
    return l;
  }

  /// Addresses to try, best first; ones not heard from for a while last.
  List<String> get candidates {
    final first = address;
    return [
      first,
      for (final a in _byRecent())
        if (a != first) a
    ];
  }

  static String urlFor(String address, int port) => 'http://${address.contains(':') ? '[$address]' : address}:$port';

  String get url => urlFor(address, port);
  List<String> get urls => [for (final a in candidates) urlFor(a, port)];

  /// A connection to [url] worked: keep using that address.
  void worked(String url) {
    final host = Uri.tryParse(url)?.host;
    if (host != null && addresses.containsKey(host)) _working = host;
  }

  bool get needsAvatar => avatarTag.isNotEmpty && _avatarFor != avatarTag;

  void markAvatar(Uint8List? bytes) {
    avatar = bytes;
    _avatarFor = avatarTag;
  }

  /// Updates from a beacon heard from [from]; true when anything visible
  /// changed.
  bool update(Beacon b, String from, {DateTime? now}) {
    final t = now ?? DateTime.now();
    final before = address;
    final changed = name != b.name || port != b.port || channel != b.channel || avatarTag != b.avatar || busy != b.busy;
    name = b.name;
    port = b.port;
    channel = b.channel;
    avatarTag = b.avatar;
    if (avatarTag.isEmpty) avatar = null;
    os = b.os;
    busy = b.busy;
    lastSeen = t;
    // Addresses the device says it has count as heard a moment before the
    // one the beacon came from, which stays first.
    for (final a in b.ips) {
      if (a != from) addresses[a] = t.subtract(const Duration(milliseconds: 1));
    }
    addresses[from] = t;
    // Addresses it no longer has and that went quiet are dropped.
    addresses.removeWhere((a, seen) => a != from && !b.ips.contains(a) && t.difference(seen) > peerTimeout);
    if (b.ips.isNotEmpty && _working != null && !addresses.containsKey(_working)) _working = null;
    return changed || before != address;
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
  Peer? seen(Beacon b, String from, {bool manual = false, DateTime? now}) {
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
          manual: manual,
          lastSeen: now);
      n.update(b, from, now: now);
      _peers[b.id] = n;
      notifyListeners();
      return n;
    }
    if (manual) p.manual = true;
    if (p.update(b, from, now: now)) notifyListeners();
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

/// Why adding a device by its address did not work.
enum AddResult { added, refused, noAnswer, notApp, badAddress }

/// Finds other devices on every local network this one is on (Wi-Fi, its
/// own hotspot, Ethernet):
///
/// * a small beacon every [beaconEvery] to the broadcast address of each
///   network, which a new device answers straight away;
/// * every [sweepEvery], and whenever the networks change, the same beacon
///   sent to each address on each network one by one, for networks that
///   drop broadcasts;
/// * devices added by hand, asked at /hello every few seconds.
class Discovery {
  final PeerDirectory directory;
  final Beacon Function({bool ask}) beacon;

  /// Called for a peer whose picture should be fetched.
  final void Function(Peer p)? onAvatar;

  /// This device's addresses; replaced in tests.
  final Future<List<LocalAddress>> Function() addresses;

  /// Called when this device's addresses change.
  final void Function(List<LocalAddress> now)? onNetwork;

  static const sweepEvery = Duration(seconds: 30);

  /// The network changed after start: connections opened on the old one
  /// should be opened again.
  final void Function()? onReopen;

  /// Android's key for the network the app is bound to.
  String _network = '';
  bool _opened = false;

  /// Addresses and ranges the user added (other subnets behind the same
  /// access point, say), such as "192.168.2.0/24" or "10.0.5.20"; kept in
  /// the settings.
  final List<String> Function() extra;

  RawDatagramSocket? _socket;
  bool _started = false;
  Timer? _timer;
  Timer? _manualTimer;
  final List<Timer> _followUps = [];
  final Set<String> _manualAddresses = {};
  List<LocalAddress> _local = [];
  List<InternetAddress> _targets = [InternetAddress('255.255.255.255')];
  DateTime _lastSweep = DateTime.fromMillisecondsSinceEpoch(0);
  bool _sweeping = false;
  bool _sweepAgain = false;

  /// Other subnets where a device was found (by hand or from another
  /// device's list): searched too, so the rest of that subnet shows up.
  final Set<String> _learned = {};

  /// When each address heard of from another device was last asked.
  final Map<String, DateTime> _asked = {};
  bool get running => _started;
  List<LocalAddress> get local => _local;

  Discovery({
    required this.directory,
    required this.beacon,
    required this.addresses,
    this.onAvatar,
    this.onNetwork,
    this.onReopen,
    List<String> Function()? extra,
  }) : extra = extra ?? (() => const []);

  Future<void> start() async {
    if (_started) return;
    _started = true;
    await networkChanged(force: true);
    _timer = Timer.periodic(beaconEvery, (t) async {
      if (t.tick % 3 == 0) await _checkNetwork();
      _send();
      _sendRemote();
      if (DateTime.now().difference(_lastSweep) >= sweepEvery) _sweep();
      directory.expire();
    });
    _manualTimer = Timer.periodic(const Duration(seconds: 5), (_) => _pollManual());
  }

  Future<void> stop() async {
    _started = false;
    _timer?.cancel();
    _manualTimer?.cancel();
    for (final t in _followUps) {
      t.cancel();
    }
    _followUps.clear();
    _timer = null;
    _manualTimer = null;
    _socket?.close();
    _socket = null;
    _opened = false;
  }

  /// A fresh socket. On Android a socket keeps the network it was made on,
  /// so after a network change the old one would still send to the old Wi-Fi.
  Future<void> _openSocket() async {
    _socket?.close();
    _socket = null;
    RawDatagramSocket s;
    try {
      s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, discoveryPort, reuseAddress: true);
    } catch (_) {
      // Port taken (a second copy of the app): send only, still useful.
      s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    }
    s.broadcastEnabled = true;
    s.listen(_onEvent, onError: (_) {});
    _socket = s;
  }

  /// Sends a beacon now, e.g. after the name or channel changed.
  void announce() {
    _send();
    _sendRemote();
  }

  /// The networks may have changed (Android says so, or a check found it):
  /// look again at once on every network, with a fresh socket, and again a
  /// few seconds later when the new network has settled.
  Future<void> networkChanged({bool force = false, String? network}) async {
    if (!_started) return;
    final now = await addresses();
    final moved = network != null && network != _network;
    if (network != null) _network = network;
    final changed = force || moved || !listEquals(now, _local);
    _local = now;
    _targets = targetsFor(_local);
    if (changed || _socket == null) {
      await _openSocket();
      onNetwork?.call(_local);
      if (_opened) onReopen?.call();
      _opened = true;
    }
    _send(ask: true);
    _sendRemote(ask: true);
    _sweep();
    if (changed) {
      for (final t in _followUps) {
        t.cancel();
      }
      _followUps
        ..clear()
        ..addAll([
          for (final s in [3, 10])
            Timer(Duration(seconds: s), () async {
              // The new network may only now have its address.
              await _checkNetwork();
              _send(ask: true);
              _sendRemote(ask: true);
              _sweep();
            }),
        ]);
    }
  }

  Future<void> _checkNetwork() async {
    final now = await addresses();
    if (!listEquals(now, _local)) await networkChanged();
  }

  /// Every address to ask one by one: the local networks, the ranges the
  /// user added, and subnets where other devices were found. At most
  /// [limit], local networks first.
  List<String> sweepList({int limit = 4096}) {
    final hosts = <String>{
      for (final l in _local) ...sweepHosts(l.ip, l.prefix),
      for (final r in extra()) ...?expandRange(r),
      for (final n in _learned) ...?expandRange(n),
    };
    for (final l in _local) {
      hosts.remove(l.ip);
    }
    return hosts.take(limit).toList();
  }

  /// Whether [ip] is on one of this device's own networks (reached by broadcast).
  bool isLocal(String ip) => _local.any((l) => sameNetwork(ip, l.ip, l.prefix));

  /// Devices on other subnets don't hear broadcasts, so they get the
  /// beacon directly, as do the addresses added by hand.
  void _sendRemote({bool ask = false}) {
    final to = <String>{
      for (final p in directory.peers)
        for (final a in p.addresses.keys)
          if (!isLocal(a) && ipToInt(a) != null) a,
      for (final r in extra())
        if (expandRange(r)?.length == 1) r.trim(),
    };
    for (final a in to) {
      _send(ask: ask, to: InternetAddress(a));
    }
  }

  /// The limited broadcast address plus each network's own broadcast
  /// address, as some routers and Windows pass only one of the two.
  static List<InternetAddress> targetsFor(List<LocalAddress> local) => [
        for (final a in {'255.255.255.255', for (final l in local) l.broadcast}) InternetAddress(a),
      ];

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

  /// Asks every address on every network to search, a few at a time.
  Future<void> _sweep() async {
    if (_socket == null) return;
    if (_sweeping) {
      _sweepAgain = true;
      return;
    }
    _sweeping = true;
    try {
      do {
        _sweepAgain = false;
        _lastSweep = DateTime.now();
        final data = beacon(ask: true).encode();
        var n = 0;
        for (final h in sweepList()) {
          final s = _socket;
          if (s == null) break;
          try {
            s.send(data, InternetAddress(h), discoveryPort);
          } catch (_) {}
          if (++n % 32 == 0) await Future<void>.delayed(const Duration(milliseconds: 15));
        }
      } while (_sweepAgain && _socket != null);
    } finally {
      _sweeping = false;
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
    heardOf(b.seen);
    if (!isLocal(d.address.address)) learnSubnet(d.address.address);
  }

  /// Addresses another device can reach (devices it knows, maybe on
  /// another subnet): each one not known here yet is asked once in a while.
  void heardOf(List<String> ips) {
    if (ips.isEmpty) return;
    final known = {for (final p in directory.peers) ...p.addresses.keys, for (final l in _local) l.ip};
    final now = DateTime.now();
    for (final ip in ips.take(32)) {
      if (known.contains(ip) || ipToInt(ip) == null) continue;
      final last = _asked[ip];
      if (last != null && now.difference(last) < sweepEvery) continue;
      _asked[ip] = now;
      _send(ask: true, to: InternetAddress(ip));
    }
    if (_asked.length > 512) _asked.removeWhere((_, t) => now.difference(t) > sweepEvery);
  }

  /// A device answered from another subnet: search the rest of its /24 too.
  void learnSubnet(String ip) {
    final v = ipToInt(ip);
    if (v == null || isLocal(ip)) return;
    final net = '${intToIp(v & 0xFFFFFF00)}/24';
    if (_learned.length < 16 && _learned.add(net)) _sweep();
  }

  Set<String> get learnedSubnets => _learned;

  /// Asks every network and range now (a range was just added).
  void searchNow() {
    _sendRemote(ask: true);
    _sweep();
  }

  /// Splits "192.168.1.20" or "192.168.1.20:47820" into host and port.
  static (String, int)? parseAddress(String input) {
    final s = input.trim().replaceAll(RegExp(r'^https?://'), '').replaceAll(RegExp(r'/.*$'), '');
    if (s.isEmpty) return null;
    final m = RegExp(r'^([^:\s]+)(?::(\d{1,5}))?$').firstMatch(s);
    if (m == null) return null;
    final port = m[2] == null ? signalPort : int.parse(m[2]!);
    if (port < 1 || port > 65535) return null;
    return (m[1]!, port);
  }

  /// Adds a device by its address (for networks that block broadcasts).
  Future<(AddResult, Peer?)> addByAddress(String input) async {
    final a = parseAddress(input);
    if (a == null) return (AddResult.badAddress, null);
    final (host, port) = a;
    final (r, p) = await _hello(host, port);
    if (p != null) {
      p.manual = true;
      _manualAddresses.add('$host:$port');
      // It may not have heard us yet: tell it straight away.
      final to = InternetAddress.tryParse(host);
      if (to != null) _send(ask: true, to: to);
      if (!isLocal(host)) learnSubnet(host);
    }
    return (r, p);
  }

  Future<(AddResult, Peer?)> _hello(String host, int port) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      final req =
          await client.getUrl(Uri.parse('${Peer.urlFor(host, port)}/hello')).timeout(const Duration(seconds: 5));
      final res = await req.close().timeout(const Duration(seconds: 5));
      final body = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 5));
      if (res.statusCode != 200) return (AddResult.notApp, null);
      final m = jsonDecode(body);
      final b = m is Map<String, dynamic> ? Beacon.fromJson(m) : null;
      if (b == null) return (AddResult.notApp, null);
      final p = directory.seen(b, host, manual: true);
      if (p != null && p.needsAvatar) onAvatar?.call(p);
      return (p == null ? AddResult.notApp : AddResult.added, p);
    } on SocketException catch (e) {
      final code = e.osError?.errorCode;
      // ECONNREFUSED (111 Linux/Android, 61 macOS, 10061 Windows): the device
      // is there, but nothing listens on the port.
      final refused = code == 111 || code == 61 || code == 10061 || e.message.toLowerCase().contains('refused');
      return (refused ? AddResult.refused : AddResult.noAnswer, null);
    } on FormatException {
      return (AddResult.notApp, null);
    } catch (_) {
      return (AddResult.noAnswer, null);
    } finally {
      client.close(force: true);
    }
  }

  void _pollManual() {
    for (final a in _manualAddresses.toList()) {
      final i = a.lastIndexOf(':');
      _hello(a.substring(0, i), int.parse(a.substring(i + 1)));
    }
  }
}
