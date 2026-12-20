import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../net/discovery.dart';
import '../net/protocol.dart';
import '../net/signal.dart';
import '../prefs.dart';
import '../system.dart';
import 'rtc.dart';

enum CallState { idle, outgoing, incoming, connecting, connected, ended }

/// One audio or video call with another device at a time.
class Calls extends ChangeNotifier {
  final Future<bool> Function(String peerId, Map<String, dynamic> msg) send;
  final PeerDirectory directory;

  /// Called when a call starts or ends, so the channel can pause.
  final void Function(bool active)? onActive;

  /// Text for the ring notification, such as "Incoming video call".
  final String Function(bool video)? ringText;

  Calls({required this.send, required this.directory, this.onActive, this.ringText});

  CallState state = CallState.idle;
  Peer? peer;
  String cid = '';
  bool video = false;
  bool muted = false;
  bool cameraOff = false;
  bool frontCamera = true;
  bool speaker = true;
  DateTime? since;

  /// Why the last call ended: 'busy', 'declined', 'no_answer', 'unreachable',
  /// 'ended', 'failed'.
  String endReason = '';

  /// Pictures shown instead of the cameras (store screenshots only).
  String? demoRemote;
  String? demoLocal;

  RTCVideoRenderer? localView;
  RTCVideoRenderer? remoteView;
  MediaStream? _local;
  MediaStream? _remote;
  Link? _link;
  Timer? _ringTimer;
  Timer? _endTimer;
  bool _offerSent = false;

  /// Network candidates that arrived before the offer they belong to (the
  /// sender may send them first).
  final List<Map<String, dynamic>> _earlyIce = [];

  bool get active => state != CallState.idle && state != CallState.ended;
  bool get hasRemoteVideo => remoteView?.srcObject?.getVideoTracks().isNotEmpty ?? false;

  static String _newCid() => Random().nextInt(1 << 31).toRadixString(36);

  void _set(CallState s) {
    state = s;
    notifyListeners();
  }

  Future<bool> _openMedia() async {
    try {
      _local = await navigator.mediaDevices.getUserMedia({
        'audio': audioConstraints(),
        'video': video ? videoConstraints(front: frontCamera) : false,
      });
    } catch (e) {
      debugPrint('call media: $e');
      if (!video) return false;
      // No camera (or it is busy): carry on with sound only.
      try {
        _local = await navigator.mediaDevices.getUserMedia({'audio': audioConstraints(), 'video': false});
        cameraOff = true;
      } catch (_) {
        return false;
      }
    }
    if (video) {
      localView = RTCVideoRenderer();
      await localView!.initialize();
      localView!.srcObject = _local;
    }
    remoteView = RTCVideoRenderer();
    await remoteView!.initialize();
    return true;
  }

  Future<void> _applySpeaker() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await Helper.setSpeakerphoneOn(speaker);
    } catch (_) {}
  }

  /// Calls [p]. Returns false when the call could not start.
  Future<bool> start(Peer p, {bool withVideo = false}) async {
    if (active) return false;
    _endTimer?.cancel();
    peer = p;
    video = withVideo;
    muted = false;
    cameraOff = false;
    speaker = withVideo || prefs.speaker;
    cid = _newCid();
    endReason = '';
    _offerSent = false;
    _set(CallState.outgoing);
    onActive?.call(true);
    if (!await _openMedia()) {
      await _finish('failed');
      return false;
    }
    if (!await send(p.id, {'t': Msg.call, 'cid': cid, 'video': withVideo})) {
      await _finish('unreachable');
      return false;
    }
    _ringTimer = Timer(const Duration(seconds: 40), () {
      if (state == CallState.outgoing) {
        send(p.id, {'t': Msg.cancel, 'cid': cid});
        _finish('no_answer');
      }
    });
    return true;
  }

  /// Answers the incoming call.
  Future<void> accept() async {
    if (state != CallState.incoming || peer == null) return;
    await System.stopRing();
    _set(CallState.connecting);
    if (!await _openMedia()) {
      await send(peer!.id, {'t': Msg.decline, 'cid': cid, 'why': 'failed'});
      await _finish('failed');
      return;
    }
    await send(peer!.id, {'t': Msg.accept, 'cid': cid});
  }

  Future<void> decline() async {
    if (state != CallState.incoming || peer == null) return;
    await send(peer!.id, {'t': Msg.decline, 'cid': cid, 'why': 'no'});
    await _finish('declined');
  }

  /// Ends the call, or stops calling.
  Future<void> hangUp() async {
    if (!active || peer == null) return;
    if (state == CallState.incoming) return decline();
    await send(peer!.id, {'t': state == CallState.outgoing ? Msg.cancel : Msg.end, 'cid': cid});
    await _finish('ended');
  }

  Future<void> toggleMute() async {
    muted = !muted;
    for (final t in _local?.getAudioTracks() ?? <MediaStreamTrack>[]) {
      t.enabled = !muted;
    }
    notifyListeners();
  }

  Future<void> toggleCamera() async {
    cameraOff = !cameraOff;
    for (final t in _local?.getVideoTracks() ?? <MediaStreamTrack>[]) {
      t.enabled = !cameraOff;
    }
    notifyListeners();
  }

  Future<void> switchCamera() async {
    final t = _local?.getVideoTracks();
    if (t == null || t.isEmpty) return;
    try {
      frontCamera = await Helper.switchCamera(t.first);
    } catch (_) {
      frontCamera = !frontCamera;
    }
    notifyListeners();
  }

  Future<void> toggleSpeaker() async {
    speaker = !speaker;
    await _applySpeaker();
    notifyListeners();
  }

  /// A call message from another device.
  Future<void> handle(Signal s) async {
    final m = s.data;
    final id = m['cid'] as String? ?? '';
    switch (s.type) {
      case Msg.call:
        final p = directory[s.from];
        if (p == null) return;
        if (active) {
          await send(s.from, {'t': Msg.decline, 'cid': id, 'why': 'busy'});
          return;
        }
        _endTimer?.cancel();
        peer = p;
        cid = id;
        video = m['video'] == true;
        muted = false;
        cameraOff = false;
        speaker = video || prefs.speaker;
        endReason = '';
        _set(CallState.incoming);
        onActive?.call(true);
        if (prefs.autoAnswer && !video) {
          await accept();
        } else {
          await System.ring(p.name, text: ringText?.call(video) ?? '');
          _ringTimer = Timer(const Duration(seconds: 45), () {
            if (state == CallState.incoming) _finish('missed');
          });
        }
      case Msg.accept:
        if (!_ours(s, id) || state != CallState.outgoing) return;
        _ringTimer?.cancel();
        _set(CallState.connecting);
        await _makeLink();
        await _link!.addStream(_local!);
        final sdp = await _link!.offer(video: video);
        _offerSent = true;
        await send(s.from, {'t': Msg.offer, 'cid': cid, 'sdp': sdp});
      case Msg.offer:
        if (!_ours(s, id) || state != CallState.connecting || _link != null) return;
        await _makeLink();
        await _link!.addStream(_local!);
        final sdp = await _link!.answer(m['sdp'] as String? ?? '');
        await send(s.from, {'t': Msg.answer, 'cid': cid, 'sdp': sdp});
      case Msg.answer:
        if (!_ours(s, id) || _link == null || !_offerSent) return;
        await _link!.accept(m['sdp'] as String? ?? '');
      case Msg.ice:
        if (!_ours(s, id)) return;
        if (_link == null) {
          _earlyIce.add(m);
        } else {
          await _link!.addIce(m);
        }
      case Msg.decline:
        if (!_ours(s, id)) return;
        await _finish(m['why'] == 'busy' ? 'busy' : 'declined');
      case Msg.cancel:
        if (!_ours(s, id)) return;
        await _finish(state == CallState.incoming ? 'missed' : 'ended');
      case Msg.end:
        if (!_ours(s, id)) return;
        await _finish('ended');
    }
  }

  bool _ours(Signal s, String id) => active && peer?.id == s.from && id == cid;

  Future<void> _makeLink() async {
    final to = peer!.id;
    final early = List.of(_earlyIce);
    _earlyIce.clear();
    _link = await Link.create(
      onIce: (c) => send(to, {'t': Msg.ice, 'cid': cid, ...Link.iceJson(c)}),
      onTrack: (stream, track) {
        _remote = stream;
        remoteView?.srcObject = stream;
        notifyListeners();
      },
      onState: (st) {
        if (st == RTCPeerConnectionState.RTCPeerConnectionStateConnected && state != CallState.connected) {
          since = DateTime.now();
          _set(CallState.connected);
          _applySpeaker();
          if (video) WakelockPlus.enable().catchError((_) {});
        } else if (st == RTCPeerConnectionState.RTCPeerConnectionStateFailed && active) {
          send(to, {'t': Msg.end, 'cid': cid});
          _finish('failed');
        }
      },
    );
    for (final m in early) {
      await _link!.addIce(m);
    }
  }

  Future<void> _finish(String why) async {
    _ringTimer?.cancel();
    _earlyIce.clear();
    await System.stopRing();
    endReason = why;
    final link = _link;
    _link = null;
    await link?.close();
    await disposeStream(_local);
    _local = null;
    _remote = null;
    final lv = localView, rv = remoteView;
    localView = null;
    remoteView = null;
    for (final v in [lv, rv]) {
      if (v == null) continue;
      v.srcObject = null;
      await v.dispose();
    }
    WakelockPlus.disable().catchError((_) {});
    since = null;
    _set(CallState.ended);
    onActive?.call(false);
    _endTimer = Timer(const Duration(milliseconds: 1600), () {
      if (state == CallState.ended) {
        peer = null;
        _set(CallState.idle);
      }
    });
  }

  /// A peer that went away mid-call ends it.
  void peerGone(String id) {
    if (active && peer?.id == id && state != CallState.connected) _finish('unreachable');
  }

  /// Shows a call without any network or camera (store screenshots).
  void demo(Peer p, CallState s, {bool withVideo = false, String? remote, String? local}) {
    peer = p;
    video = withVideo;
    demoRemote = remote;
    demoLocal = local;
    since = DateTime.now().subtract(const Duration(minutes: 2, seconds: 14));
    state = s;
    notifyListeners();
  }

  /// Back to no call, without messages (tests and screenshots).
  void clearDemo() {
    peer = null;
    demoRemote = null;
    demoLocal = null;
    state = CallState.idle;
    notifyListeners();
  }

  MediaStream? get remoteStream => _remote;
}
