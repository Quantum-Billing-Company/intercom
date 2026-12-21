import 'dart:convert';

/// Tag in every discovery packet, so other apps on the same port are ignored.
const appTag = 'quantum-intercom';
const protocolVersion = 1;

/// UDP port the discovery beacons go to (broadcast on the local network).
const discoveryPort = 47821;

/// First TCP port tried for the signalling server (HTTP + WebSocket).
const signalPort = 47820;

/// How often a device says it is here, and how long it stays listed after its
/// last beacon.
const beaconEvery = Duration(seconds: 2);
const peerTimeout = Duration(seconds: 9);

/// Walkie-talkie channels, numbered from 1.
const channelCount = 16;

/// What a device says about itself in a discovery beacon and at /hello.
class Beacon {
  final String id;
  final String name;
  final int port;
  final int channel;

  /// Changes whenever the profile picture changes; empty when there is none.
  final String avatar;

  /// android, windows, ...
  final String os;

  /// In a call with someone.
  final bool busy;

  /// Asking everyone to answer at once (sent when the app starts).
  final bool ask;

  /// Every address the device has on its local networks, so the others can
  /// still reach it when it is on two networks or moves to another one.
  final List<String> ips;

  /// Addresses of other devices this one knows, so devices on other subnets
  /// that only some can reach are passed along.
  final List<String> seen;

  const Beacon({
    required this.id,
    required this.name,
    required this.port,
    this.channel = 1,
    this.avatar = '',
    this.os = '',
    this.busy = false,
    this.ask = false,
    this.ips = const [],
    this.seen = const [],
  });

  Map<String, dynamic> toJson() => {
        'app': appTag,
        'v': protocolVersion,
        'id': id,
        'name': name,
        'port': port,
        'ch': channel,
        if (avatar.isNotEmpty) 'av': avatar,
        if (os.isNotEmpty) 'os': os,
        if (busy) 'busy': true,
        if (ask) 'ask': true,
        if (ips.isNotEmpty) 'ips': ips,
        if (seen.isNotEmpty) 'seen': seen,
      };

  List<int> encode() => utf8.encode(jsonEncode(toJson()));

  /// The beacon in [data], or null for anything that is not a valid beacon
  /// from this app.
  static Beacon? decode(List<int> data) {
    if (data.length > 4096) return null;
    try {
      final m = jsonDecode(utf8.decode(data));
      return m is Map<String, dynamic> ? fromJson(m) : null;
    } catch (_) {
      return null;
    }
  }

  static Beacon? fromJson(Map<String, dynamic> m) {
    if (m['app'] != appTag) return null;
    final id = m['id'], name = m['name'], port = m['port'];
    if (id is! String || id.isEmpty || id.length > 64) return null;
    if (port is! int || port <= 0 || port > 65535) return null;
    final ch = m['ch'];
    final ips = m['ips'];
    final seen = m['seen'];
    return Beacon(
      id: id,
      name: (name is String ? name : '').trim().characters(60),
      port: port,
      channel: ch is int && ch >= 1 && ch <= channelCount ? ch : 1,
      avatar: m['av'] is String ? m['av'] as String : '',
      os: m['os'] is String ? m['os'] as String : '',
      busy: m['busy'] == true,
      ask: m['ask'] == true,
      ips: ips is List
          ? [
              for (final a in ips.take(8))
                if (a is String && _ipv4.hasMatch(a)) a
            ]
          : const [],
      seen: seen is List
          ? [
              for (final a in seen.take(32))
                if (a is String && _ipv4.hasMatch(a)) a
            ]
          : const [],
    );
  }
}

final _ipv4 = RegExp(r'^(\d{1,3}\.){3}\d{1,3}$');

extension on String {
  /// At most [n] UTF-16 units, never cutting a surrogate pair in half.
  String characters(int n) {
    if (length <= n) return this;
    var end = n;
    final c = codeUnitAt(end - 1);
    if (c >= 0xD800 && c <= 0xDBFF) end--;
    return substring(0, end);
  }
}

/// Signalling message kinds sent over the WebSocket between two devices.
class Msg {
  Msg._();

  // Direct calls.
  static const call = 'call'; // {cid, video}
  static const accept = 'accept'; // {cid}
  static const decline = 'decline'; // {cid, why: busy|no}
  static const cancel = 'cancel'; // {cid}
  static const end = 'end'; // {cid}
  static const offer = 'offer'; // {cid, sdp}
  static const answer = 'answer'; // {cid, sdp}
  static const ice = 'ice'; // {cid, c, mid, idx}

  // Channel (push-to-talk) audio.
  static const gOffer = 'g-offer'; // {ch, sdp}
  static const gAnswer = 'g-answer'; // {ch, sdp}
  static const gIce = 'g-ice'; // {ch, c, mid, idx}
  static const gBye = 'g-bye'; // {ch}
  static const talk = 'talk'; // {ch, on}

  /// Asks the other side who it is right after connecting.
  static const hello = 'hello'; // {id, name, port, ch, av}
}
