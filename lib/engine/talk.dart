import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../net/discovery.dart';
import '../net/protocol.dart';
import '../net/signal.dart';
import '../prefs.dart';
import '../system.dart';
import 'rtc.dart';

/// The walkie-talkie channel: an audio connection to every device on the
/// same channel, with this device's microphone switched on only while the
/// talk button is held (or always, with open mic).
///
/// Of each pair, the device with the smaller id makes the offer, so two
/// devices that find each other at once still end up with one connection.
class Talk extends ChangeNotifier {
  final Future<bool> Function(String peerId, Map<String, dynamic> msg) send;
  final PeerDirectory directory;
  final String Function() selfId;

  Talk({required this.send, required this.directory, required this.selfId});

  final Map<String, Link> _links = {};
  final Map<String, DateTime> _talkers = {};
  final Set<String> _connected = {};

  /// Each connection's session id (made by the side that offers), so
  /// candidates for a new connection never land on an old one.
  final Map<String, String> _sid = {};

  /// Candidates that came before the offer they belong to, by device/session.
  final Map<String, List<Map<String, dynamic>>> _earlyIce = {};
  int _sidCount = 0;
  MediaStream? _mic;
  bool _running = false;
  bool _suspended = false;
  bool _syncing = false;
  bool _again = false;
  Timer? _timer;

  /// Holding the talk button.
  bool talking = false;

  /// The microphone could not be opened (no permission or no device).
  bool micError = false;

  int get channel => prefs.channel;
  bool get running => _running;
  bool get suspended => _suspended;

  /// Devices on this channel that are talking now.
  List<Peer> get talkers => [
        for (final id in _talkers.keys)
          if (directory[id] != null) directory[id]!
      ];

  /// Devices on this channel, and whether each one's audio is connected.
  List<Peer> get members => directory.onChannel(channel);
  bool isConnected(String id) => _connected.contains(id);

  bool get micOpen => talking || prefs.openMic;

  Future<void> start() async {
    if (_running) return;
    _running = true;
    directory.addListener(_onDirectory);
    await _openMic();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) {
      // A talker who went quiet without saying so is cleared after two minutes.
      final old = DateTime.now().subtract(const Duration(minutes: 2));
      final before = _talkers.length;
      _talkers.removeWhere((_, t) => t.isBefore(old));
      if (_talkers.length != before) notifyListeners();
      sync();
    });
    await sync();
  }

  Future<void> stop() async {
    _running = false;
    _timer?.cancel();
    directory.removeListener(_onDirectory);
    await _closeAll(bye: true);
    await disposeStream(_mic);
    _mic = null;
  }

  Future<void> _openMic() async {
    if (_mic != null) return;
    try {
      _mic = await navigator.mediaDevices.getUserMedia({'audio': audioConstraints(), 'video': false});
      micError = false;
      _applyMic();
      await applySpeaker();
    } catch (e) {
      debugPrint('mic: $e');
      micError = true;
    }
    notifyListeners();
  }

  /// A walkie-talkie plays on the loudspeaker (Android would pick the
  /// earpiece for a voice connection), unless that setting is off.
  Future<void> applySpeaker() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await Helper.setSpeakerphoneOn(prefs.speaker);
    } catch (_) {}
  }

  /// Opens the microphone again, e.g. after the echo settings changed.
  Future<void> reopenMic() async {
    if (!_running) return;
    await _closeAll(bye: true);
    await disposeStream(_mic);
    _mic = null;
    if (!_suspended) await _openMic();
    await sync();
  }

  void _applyMic() {
    final on = micOpen && !_suspended;
    for (final t in _mic?.getAudioTracks() ?? <MediaStreamTrack>[]) {
      t.enabled = on;
    }
  }

  void _onDirectory() {
    // Devices that left lose their talking mark straight away.
    final before = _talkers.length;
    _talkers.removeWhere((id, _) => directory[id]?.channel != channel);
    if (_talkers.length != before) notifyListeners();
    sync();
  }

  /// Connects to devices that joined the channel and drops those that left.
  Future<void> sync() async {
    if (!_running || _suspended) return;
    if (_syncing) {
      _again = true;
      return;
    }
    _syncing = true;
    try {
      do {
        _again = false;
        if (_mic == null && !micError) await _openMic();
        final want = {
          for (final p in members)
            if (!p.busy) p.id
        };
        for (final id in _links.keys.toList()) {
          if (!want.contains(id)) await _drop(id, bye: true);
        }
        for (final id in want) {
          if (_links.containsKey(id)) continue;
          if (selfId().compareTo(id) < 0) await _offerTo(id);
        }
      } while (_again);
    } finally {
      _syncing = false;
    }
  }

  Future<Link> _newLink(String id, String sid) async {
    late final Link l;
    l = await Link.create(
      onIce: (c) => send(id, {'t': Msg.gIce, 'ch': channel, 'sid': sid, ...Link.iceJson(c)}),
      onState: (s) {
        if (s == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
          if (_connected.add(id)) notifyListeners();
        } else if (s == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
            s == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
          // Made again on the next sync.
          if (identical(_links[id], l)) _drop(id);
        } else if (s == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
          if (identical(_links[id], l) && _connected.remove(id)) notifyListeners();
        }
      },
    );
    if (_mic != null) {
      await l.addStream(_mic!);
    } else {
      await l.receive();
    }
    return l;
  }

  Future<void> _offerTo(String id) async {
    final sid = '${selfId()}-${DateTime.now().microsecondsSinceEpoch}-${_sidCount++}';
    final l = await _newLink(id, sid);
    _links[id] = l;
    _sid[id] = sid;
    final sdp = await l.offer();
    if (!await send(id, {'t': Msg.gOffer, 'ch': channel, 'sid': sid, 'sdp': sdp})) await _drop(id);
  }

  Future<void> _drop(String id, {bool bye = false}) async {
    final l = _links.remove(id);
    final sid = _sid.remove(id);
    _earlyIce.removeWhere((k, _) => k.startsWith('$id/'));
    _connected.remove(id);
    _talkers.remove(id);
    if (bye) send(id, {'t': Msg.gBye, 'ch': channel, if (sid != null) 'sid': sid});
    await l?.close();
    notifyListeners();
  }

  Future<void> _closeAll({bool bye = false}) async {
    for (final id in _links.keys.toList()) {
      await _drop(id, bye: bye);
    }
  }

  /// A channel message from another device.
  Future<void> handle(Signal s) async {
    if (!_running) return;
    final ch = s.data['ch'];
    final mine = ch == channel;
    switch (s.type) {
      case Msg.gOffer:
        if (!mine || _suspended) {
          send(s.from, {'t': Msg.gBye, 'ch': ch, 'sid': s.data['sid']});
          return;
        }
        final sid = s.data['sid'] as String? ?? '';
        final early = _earlyIce.remove('${s.from}/$sid') ?? const <Map<String, dynamic>>[];
        // A new offer replaces any older connection (the other side restarted).
        if (_links.containsKey(s.from)) await _drop(s.from);
        final l = await _newLink(s.from, sid);
        _links[s.from] = l;
        _sid[s.from] = sid;
        for (final m in early) {
          await l.addIce(m);
        }
        final sdp = await l.answer(s.data['sdp'] as String? ?? '');
        await send(s.from, {'t': Msg.gAnswer, 'ch': channel, 'sid': sid, 'sdp': sdp});
      case Msg.gAnswer:
        if (mine && _sid[s.from] == s.data['sid']) await _links[s.from]?.accept(s.data['sdp'] as String? ?? '');
      case Msg.gIce:
        if (!mine) return;
        final sid = s.data['sid'] as String? ?? '';
        final l = _links[s.from];
        if (l != null && _sid[s.from] == sid) {
          await l.addIce(s.data);
        } else {
          // Its offer has not arrived yet.
          final q = _earlyIce.putIfAbsent('${s.from}/$sid', () => []);
          if (q.length < 50) q.add(s.data);
          if (_earlyIce.length > 40) _earlyIce.remove(_earlyIce.keys.first);
        }
      case Msg.gBye:
        final sid = s.data['sid'];
        if (_links.containsKey(s.from) && (sid == null || sid == _sid[s.from])) await _drop(s.from);
      case Msg.talk:
        if (!mine) return;
        final on = s.data['on'] == true;
        final was = _talkers.containsKey(s.from);
        if (on) {
          _talkers[s.from] = DateTime.now();
        } else {
          _talkers.remove(s.from);
        }
        if (was != on) {
          if (prefs.beeps) System.beep(start: on);
          notifyListeners();
        }
    }
  }

  /// Starts talking on the channel.
  void press() {
    if (talking || _suspended) return;
    talking = true;
    _applyMic();
    if (prefs.beeps) System.beep(start: true);
    _announce(true);
    notifyListeners();
  }

  /// Stops talking.
  void release() {
    if (!talking) return;
    talking = false;
    _applyMic();
    if (!prefs.openMic) _announce(false);
    notifyListeners();
  }

  void _announce(bool on) {
    for (final p in members) {
      if (_links.containsKey(p.id)) send(p.id, {'t': Msg.talk, 'ch': channel, 'on': on});
    }
  }

  /// Open mic changed in the settings.
  void openMicChanged() {
    _applyMic();
    _announce(micOpen);
    notifyListeners();
  }

  /// Moves to channel [ch]: leaves the old one and joins the new one.
  Future<void> setChannel(int ch) async {
    if (ch == channel) return;
    release();
    await _closeAll(bye: true);
    _talkers.clear();
    await prefs.set('channel', ch);
    notifyListeners();
    await sync();
  }

  /// Pauses the channel during a call, and picks it up again after.
  Future<void> suspend(bool on) async {
    if (_suspended == on) return;
    _suspended = on;
    if (on) {
      talking = false;
      await _closeAll(bye: true);
      // A call opens its own microphone.
      await disposeStream(_mic);
      _mic = null;
    }
    notifyListeners();
    if (!on && _running) {
      await _openMic();
      await sync();
    }
  }

  /// Marks [ids] as talking without a network (store screenshots).
  void demo({List<String> talking = const [], List<String> connected = const [], bool reset = false}) {
    if (reset) _talkers.clear();
    for (final id in talking) {
      _talkers[id] = DateTime.now();
    }
    _connected.addAll(connected);
    notifyListeners();
  }
}
