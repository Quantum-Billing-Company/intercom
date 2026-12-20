import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../prefs.dart';

/// Local network only: no STUN or TURN servers, just the device's own
/// addresses, so nothing leaves the Wi-Fi.
const rtcConfig = <String, dynamic>{
  'iceServers': <Map<String, dynamic>>[],
  'sdpSemantics': 'unified-plan',
  'iceCandidatePoolSize': 0,
};

/// getUserMedia constraints with the echo, noise and volume settings.
Map<String, dynamic> audioConstraints() {
  final aec = prefs.echoCancel, ns = prefs.noiseSuppress, agc = prefs.autoGain;
  return {
    'echoCancellation': aec,
    'noiseSuppression': ns,
    'autoGainControl': agc,
    'mandatory': {
      'googEchoCancellation': '$aec',
      'googEchoCancellation2': '$aec',
      'googDAEchoCancellation': '$aec',
      'googNoiseSuppression': '$ns',
      'googAutoGainControl': '$agc',
      'googHighpassFilter': 'true',
    },
    'optional': <Map<String, dynamic>>[],
  };
}

Map<String, dynamic> videoConstraints({bool front = true}) {
  final hd = prefs.video == 'hd';
  return {
    'facingMode': front ? 'user' : 'environment',
    'width': {'ideal': hd ? 1280 : 640},
    'height': {'ideal': hd ? 720 : 480},
    'frameRate': {'ideal': 24, 'max': 30},
  };
}

/// One WebRTC connection to another device, with the candidates that arrive
/// before the remote description held back until it is set.
class Link {
  final RTCPeerConnection pc;
  final List<RTCIceCandidate> _early = [];
  bool _haveRemote = false;
  bool closed = false;

  Link._(this.pc);

  static Future<Link> create({
    required void Function(RTCIceCandidate c) onIce,
    void Function(MediaStream s, MediaStreamTrack t)? onTrack,
    void Function(RTCPeerConnectionState s)? onState,
  }) async {
    final pc = await createPeerConnection(rtcConfig);
    final l = Link._(pc);
    pc.onIceCandidate = (c) {
      if (c.candidate != null && c.candidate!.isNotEmpty) onIce(c);
    };
    pc.onTrack = (e) {
      if (e.streams.isNotEmpty) onTrack?.call(e.streams.first, e.track);
    };
    pc.onConnectionState = (s) => onState?.call(s);
    return l;
  }

  Future<void> addStream(MediaStream s) async {
    for (final t in s.getTracks()) {
      await pc.addTrack(t, s);
    }
  }

  /// Receives audio (and video) even when sending nothing yet.
  Future<void> receive({bool video = false}) async {
    await pc.addTransceiver(
        kind: RTCRtpMediaType.RTCRtpMediaTypeAudio,
        init: RTCRtpTransceiverInit(direction: TransceiverDirection.RecvOnly));
    if (video) {
      await pc.addTransceiver(
          kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
          init: RTCRtpTransceiverInit(direction: TransceiverDirection.RecvOnly));
    }
  }

  Future<String> offer({bool video = false}) async {
    final o = await pc.createOffer({'offerToReceiveAudio': true, 'offerToReceiveVideo': video});
    await pc.setLocalDescription(o);
    return o.sdp ?? '';
  }

  Future<String> answer(String sdp) async {
    await pc.setRemoteDescription(RTCSessionDescription(sdp, 'offer'));
    await _flush();
    final a = await pc.createAnswer();
    await pc.setLocalDescription(a);
    return a.sdp ?? '';
  }

  Future<void> accept(String sdp) async {
    await pc.setRemoteDescription(RTCSessionDescription(sdp, 'answer'));
    await _flush();
  }

  Future<void> addIce(Map<String, dynamic> m) async {
    final c = RTCIceCandidate(m['c'] as String?, m['mid'] as String?, (m['idx'] as num?)?.toInt());
    if (!_haveRemote) {
      _early.add(c);
      return;
    }
    try {
      await pc.addCandidate(c);
    } catch (_) {}
  }

  Future<void> _flush() async {
    _haveRemote = true;
    for (final c in _early) {
      try {
        await pc.addCandidate(c);
      } catch (_) {}
    }
    _early.clear();
  }

  static Map<String, dynamic> iceJson(RTCIceCandidate c) => {'c': c.candidate, 'mid': c.sdpMid, 'idx': c.sdpMLineIndex};

  Future<void> close() async {
    if (closed) return;
    closed = true;
    try {
      await pc.close();
    } catch (_) {}
    try {
      await pc.dispose();
    } catch (_) {}
  }
}

/// Stops and releases every track of [s].
Future<void> disposeStream(MediaStream? s) async {
  if (s == null) return;
  for (final t in s.getTracks()) {
    try {
      await t.stop();
    } catch (_) {}
  }
  try {
    await s.dispose();
  } catch (_) {}
}
