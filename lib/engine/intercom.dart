import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../net/discovery.dart';
import '../net/netinfo.dart';
import '../net/protocol.dart';
import '../net/signal.dart';
import '../prefs.dart';
import '../strings.dart';
import '../system.dart';
import 'calls.dart';
import 'talk.dart';

/// Everything that runs on the network: the signalling server, discovery,
/// the channel and calls. One per app.
class Intercom extends ChangeNotifier {
  Intercom._() {
    directory = PeerDirectory(selfId: () => prefs.id)..myChannel = () => prefs.channel;
    hub = SignalHub(
      me: () => beacon(),
      avatar: () => prefs.avatar,
      onHello: _hello,
      onConnected: (id, url) => directory[id]?.worked(url),
    );
    discovery = Discovery(
      directory: directory,
      beacon: beacon,
      onAvatar: fetchAvatar,
      addresses: () => localAddresses(native: System.interfaces),
      onNetwork: (l) {
        addresses = [for (final a in l) a.ip];
        notifyListeners();
      },
      // Connections made on the old network may be stuck on it.
      onReopen: () async {
        if (started) await hub.restart();
        discovery.announce();
      },
      extra: () => prefs.extraHosts,
    );
    calls = Calls(
      send: sendTo,
      directory: directory,
      onActive: _callActive,
      ringText: (v) => tr(v ? 'incoming_video' : 'incoming_audio'),
    );
    talk = Talk(send: sendTo, directory: directory, selfId: () => prefs.id);
    directory.addListener(_onPeers);
  }
  static final instance = Intercom._();

  late final PeerDirectory directory;
  late final SignalHub hub;
  late final Discovery discovery;
  late final Calls calls;
  late final Talk talk;

  bool started = false;
  String? startError;
  StreamSubscription<Signal>? _sub;
  final Set<String> _known = {};
  final Set<String> _fetching = {};

  /// This device's addresses on the local network, for the home screen.
  List<String> addresses = [];

  static String get os => kIsWeb ? 'web' : Platform.operatingSystem;

  Beacon beacon({bool ask = false}) => Beacon(
        id: prefs.id,
        name: prefs.name,
        port: hub.port,
        channel: prefs.channel,
        avatar: prefs.avatarTag,
        os: os,
        busy: calls.active,
        ask: ask,
        ips: [for (final a in discovery.local) a.ip],
        seen: [for (final p in directory.peers) ...p.addresses.keys].take(32).toList(),
      );

  Future<void> start() async {
    if (started) return;
    started = true;
    startError = null;
    try {
      System.onNetworkChanged = (n) => discovery.networkChanged(network: n);
      await System.useLan(true);
      await System.multicastLock(true);
      await hub.start();
      _sub = hub.messages.listen(_onSignal);
      await discovery.start();
      await talk.start();
      await applyBackground();
    } catch (e) {
      startError = '$e';
      debugPrint('intercom start: $e');
    }
    notifyListeners();
  }

  Future<void> stop() async {
    if (!started) return;
    started = false;
    await calls.hangUp();
    await talk.stop();
    await _sub?.cancel();
    await discovery.stop();
    await hub.stop();
    await System.multicastLock(false);
    await System.useLan(false);
    await System.background(false);
  }

  /// Looks at this device's networks again (after the app comes back to
  /// the front, or Wi-Fi changed), and asks every network who is there.
  Future<void> refreshAddresses() async {
    if (discovery.running) {
      await discovery.networkChanged();
    } else {
      addresses = [for (final a in await localAddresses(native: System.interfaces)) a.ip];
      notifyListeners();
    }
  }

  /// The background service follows the setting (Android).
  Future<void> applyBackground() async {
    await System.background(prefs.background,
        title: tr('bg_title'), text: tr('bg_text').replaceAll('{ch}', '${prefs.channel}'));
  }

  /// Name, picture or channel changed: tell everyone now.
  void profileChanged() {
    discovery.announce();
    if (prefs.background) applyBackground();
    notifyListeners();
  }

  /// Adds a device, or a range to search ("192.168.2.0/24", "192.168.2.*",
  /// "192.168.2.10-50"), for devices on another subnet. Ranges and devices
  /// that answered are kept, so they are searched after a restart too.
  Future<(AddResult, Peer?, int)> addAddress(String input) async {
    final range = expandRange(input.trim());
    if (range != null && range.length > 1) {
      _keepExtra(input.trim());
      discovery.searchNow();
      return (AddResult.added, null, range.length);
    }
    final (r, p) = await discovery.addByAddress(input);
    final a = Discovery.parseAddress(input);
    if (p != null && a != null && a.$2 == signalPort) _keepExtra(a.$1);
    return (r, p, 1);
  }

  void _keepExtra(String v) {
    final l = prefs.extraHosts;
    if (!l.contains(v)) prefs.set('extra_hosts', [...l, v]);
  }

  Future<void> removeExtra(String v) => prefs.set('extra_hosts', [
        for (final e in prefs.extraHosts)
          if (e != v) e
      ]);

  Future<bool> sendTo(String peerId, Map<String, dynamic> msg) async {
    final p = directory[peerId];
    if (p == null) return false;
    return hub.send(peerId, p.urls, msg);
  }

  void _hello(Beacon b, String address) {
    final p = directory.seen(b, address);
    if (p != null && p.needsAvatar) fetchAvatar(p);
  }

  Future<void> _onSignal(Signal s) async {
    try {
      if (s.type.startsWith('g-') || s.type == Msg.talk) {
        await talk.handle(s);
      } else {
        await calls.handle(s);
      }
    } catch (e) {
      debugPrint('signal ${s.type}: $e');
    }
  }

  void _callActive(bool on) {
    talk.suspend(on);
    System.talkKeys(!on && prefs.keysTalk);
    discovery.announce();
  }

  void _onPeers() {
    final now = {for (final p in directory.peers) p.id};
    for (final id in _known.difference(now)) {
      calls.peerGone(id);
    }
    _known
      ..clear()
      ..addAll(now);
  }

  /// Fetches the profile picture of [p] from that device.
  Future<void> fetchAvatar(Peer p) async {
    if (_fetching.contains(p.id) || p.avatarTag.isEmpty) return;
    _fetching.add(p.id);
    final tag = p.avatarTag;
    try {
      final r = await http.get(Uri.parse('${p.url}/avatar')).timeout(const Duration(seconds: 5));
      if (p.avatarTag == tag) p.markAvatar(r.statusCode == 200 && r.bodyBytes.isNotEmpty ? r.bodyBytes : null);
      directory.changed();
    } catch (_) {
    } finally {
      _fetching.remove(p.id);
    }
  }
}

final intercom = Intercom.instance;
