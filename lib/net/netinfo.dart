import 'dart:io';

/// One IPv4 address of this device, with its network's size.
class LocalAddress {
  final String name;
  final String ip;

  /// The network prefix length, such as 24 for 255.255.255.0.
  final int prefix;

  /// True when the prefix came from the system; false when it is the /24
  /// guess (Dart does not report prefixes on Windows).
  final bool known;

  const LocalAddress({required this.name, required this.ip, this.prefix = 24, this.known = false});

  String get broadcast => broadcastOf(ip, prefix);

  @override
  bool operator ==(Object other) => other is LocalAddress && other.ip == ip && other.prefix == prefix;

  @override
  int get hashCode => Object.hash(ip, prefix);

  @override
  String toString() => '$name $ip/$prefix';
}

int? ipToInt(String ip) {
  final p = ip.split('.');
  if (p.length != 4) return null;
  var v = 0;
  for (final s in p) {
    final n = int.tryParse(s);
    if (n == null || n < 0 || n > 255) return null;
    v = (v << 8) | n;
  }
  return v;
}

String intToIp(int v) => [(v >> 24) & 255, (v >> 16) & 255, (v >> 8) & 255, v & 255].join('.');

int _mask(int prefix) => prefix <= 0 ? 0 : (0xFFFFFFFF << (32 - prefix)) & 0xFFFFFFFF;

/// The broadcast address of [ip]'s network, such as 192.168.1.255 for
/// 192.168.1.20/24 or 10.0.3.255 for 10.0.0.7/22.
String broadcastOf(String ip, int prefix) {
  final v = ipToInt(ip);
  if (v == null || prefix < 1 || prefix > 30) return '255.255.255.255';
  return intToIp((v | (~_mask(prefix) & 0xFFFFFFFF)) & 0xFFFFFFFF);
}

/// Whether [a] and [b] are on the same network of size [prefix].
bool sameNetwork(String a, String b, int prefix) {
  final x = ipToInt(a), y = ipToInt(b);
  if (x == null || y == null) return false;
  final m = _mask(prefix);
  return (x & m) == (y & m);
}

/// Every other address on [ip]'s network, to ask one by one when broadcasts
/// don't get through. Networks bigger than [widest] (a /22, 1022 hosts) are
/// asked only around this device, in its /24.
List<String> sweepHosts(String ip, int prefix, {int widest = 22}) {
  final v = ipToInt(ip);
  if (v == null) return const [];
  final p = prefix < widest ? 24 : prefix;
  if (p > 30) return const [];
  final m = _mask(p);
  final net = v & m;
  final last = (net | (~m & 0xFFFFFFFF)) & 0xFFFFFFFF;
  return [
    for (var h = net + 1; h < last; h++)
      if (h != v) intToIp(h)
  ];
}

/// This device's IPv4 addresses on the local networks (Wi-Fi, hotspot,
/// Ethernet), from [native] when the platform reports prefixes (Android),
/// otherwise from Dart with a /24 guess.
Future<List<LocalAddress>> localAddresses({Future<List<Map<dynamic, dynamic>>?> Function()? native}) async {
  final out = <LocalAddress>[];
  final fromSystem = native == null ? null : await native();
  if (fromSystem != null && fromSystem.isNotEmpty) {
    for (final m in fromSystem) {
      final ip = m['ip'], prefix = m['prefix'];
      if (ip is! String || ipToInt(ip) == null || ip.startsWith('127.')) continue;
      out.add(LocalAddress(
          name: m['name'] as String? ?? '',
          ip: ip,
          prefix: prefix is int && prefix > 0 ? prefix : 24,
          known: prefix is int));
    }
  } else {
    try {
      for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
        for (final a in i.addresses) {
          if (a.isLoopback || a.isLinkLocal) continue;
          out.add(LocalAddress(name: i.name, ip: a.address));
        }
      }
    } catch (_) {}
  }
  // Mobile data, VPNs and tunnels never have the other devices on them.
  out.removeWhere((a) => !isLanInterface(a.name) || sameNetwork(a.ip, '100.64.0.0', 10));
  return out;
}

/// False for mobile data, VPN and tunnel interfaces (by their usual names).
bool isLanInterface(String name) {
  final n = name.toLowerCase();
  const skip = ['rmnet', 'ccmni', 'pdp', 'wwan', 'v4-', 'clat', 'dummy', 'tun', 'ppp', 'ipsec', 'utun', 'tap'];
  return !skip.any(n.startsWith);
}

/// The addresses in a range the user typed, or null when it is not one:
/// "192.168.2.20", "192.168.2.0/24" (a /22 or smaller), "192.168.2.*" or
/// "192.168.2.10-50". At most [max] addresses.
List<String>? expandRange(String input, {int max = 1024}) {
  final s = input.trim();
  if (ipToInt(s) != null) return [s];
  final star = RegExp(r'^(\d{1,3}\.\d{1,3}\.\d{1,3})\.\*$').firstMatch(s);
  if (star != null) return expandRange('${star[1]}.0/24', max: max);
  final cidr = RegExp(r'^([\d.]+)/(\d{1,2})$').firstMatch(s);
  if (cidr != null) {
    final v = ipToInt(cidr[1]!);
    final p = int.parse(cidr[2]!);
    if (v == null || p < 22 || p > 32) return null;
    if (p >= 31) return [cidr[1]!];
    final m = _mask(p);
    final net = v & m, last = (net | (~m & 0xFFFFFFFF)) & 0xFFFFFFFF;
    return [for (var h = net + 1; h < last && h - net <= max; h++) intToIp(h)];
  }
  final dash = RegExp(r'^(\d{1,3}\.\d{1,3}\.\d{1,3})\.(\d{1,3})-(\d{1,3})$').firstMatch(s);
  if (dash != null) {
    final a = int.parse(dash[2]!), b = int.parse(dash[3]!);
    if (a > b || b > 255 || ipToInt('${dash[1]}.$a') == null) return null;
    return [for (var i = a; i <= b && i - a < max; i++) '${dash[1]}.$i'];
  }
  return null;
}
