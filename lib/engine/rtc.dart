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

/// Camera size, frame rate and sending rates for each video quality. On a
/// local network there is room for far more than WebRTC's internet-minded
/// defaults (which start near 0.3 Mbit/s and drop the picture size first).
class VideoQuality {
  final String key;
  final int width, height, fps;

  /// Kilobits per second: the most to send, where to start, and the least.
  final int maxKbps, startKbps, minKbps;
  const VideoQuality(this.key, this.width, this.height, this.fps, this.maxKbps, this.startKbps, this.minKbps);

  static const sd = VideoQuality('sd', 640, 480, 30, 1500, 800, 300);
  static const hd = VideoQuality('hd', 1280, 720, 30, 4000, 2500, 1000);
  static const fhd = VideoQuality('fhd', 1920, 1080, 30, 8000, 5000, 2000);
  static const all = [sd, hd, fhd];

  static VideoQuality of(String key) => all.firstWhere((q) => q.key == key, orElse: () => hd);
}

VideoQuality get videoQuality => VideoQuality.of(prefs.video);

Map<String, dynamic> videoConstraints({bool front = true}) {
  final q = videoQuality;
  return {
    'facingMode': front ? 'user' : 'environment',
    'width': q.width,
    'height': q.height,
    'frameRate': q.fps,
  };
}

const _videoCodecs = {'VP8', 'VP9', 'H264', 'H265', 'AV1'};

/// Raises the sending rates in an SDP for the local network: for each video
/// codec it sets where the bitrate starts and its floor and ceiling, and Opus
/// voice gets 48 kbit/s with error correction. Everything else is kept.
String tuneSdp(String sdp, VideoQuality q) {
  final eol = sdp.contains('\r\n') ? '\r\n' : '\n';
  final lines = sdp.split(eol);
  if (lines.isNotEmpty && lines.last.isEmpty) lines.removeLast();
  final codec = <String, String>{}; // payload type -> codec name, per section
  final out = <String>[];
  var kind = '';
  final fmtpSeen = <String>{};

  void closeSection() {
    // Codecs that had no fmtp line get one.
    for (final e in codec.entries) {
      if (fmtpSeen.contains(e.key)) continue;
      final add = _params(kind, e.value, q);
      if (add != null) out.add('a=fmtp:${e.key} $add');
    }
    codec.clear();
    fmtpSeen.clear();
  }

  for (final l in lines) {
    if (l.startsWith('m=')) {
      closeSection();
      kind = l.substring(2).split(' ').first;
    }
    final rtp = RegExp(r'^a=rtpmap:(\d+) ([^/]+)/').firstMatch(l);
    if (rtp != null) codec[rtp[1]!] = rtp[2]!.toUpperCase();
    final fmtp = RegExp(r'^a=fmtp:(\d+) (.*)$').firstMatch(l);
    if (fmtp != null && codec.containsKey(fmtp[1])) {
      fmtpSeen.add(fmtp[1]!);
      final add = _params(kind, codec[fmtp[1]]!, q);
      if (add != null) {
        final keep = fmtp[2]!
            .split(';')
            .map((x) => x.trim())
            .where((x) => x.isNotEmpty && !add.split(';').any((a) => x.startsWith('${a.split('=').first}=')))
            .join(';');
        out.add('a=fmtp:${fmtp[1]} ${keep.isEmpty ? add : '$keep;$add'}');
        continue;
      }
    }
    out.add(l);
  }
  closeSection();
  return '${out.join(eol)}$eol';
}

String? _params(String kind, String codec, VideoQuality q) {
  if (kind == 'video' && _videoCodecs.contains(codec)) {
    return 'x-google-start-bitrate=${q.startKbps};x-google-min-bitrate=${q.minKbps};x-google-max-bitrate=${q.maxKbps}';
  }
  if (kind == 'audio' && codec == 'OPUS') return 'maxaveragebitrate=48000;useinbandfec=1';
  return null;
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
    final sdp = tuneSdp(o.sdp ?? '', videoQuality);
    await pc.setLocalDescription(RTCSessionDescription(sdp, o.type));
    await tuneSenders();
    return sdp;
  }

  Future<String> answer(String sdp) async {
    await pc.setRemoteDescription(RTCSessionDescription(tuneSdp(sdp, videoQuality), 'offer'));
    await _flush();
    final a = await pc.createAnswer();
    final local = tuneSdp(a.sdp ?? '', videoQuality);
    await pc.setLocalDescription(RTCSessionDescription(local, a.type));
    await tuneSenders();
    return local;
  }

  Future<void> accept(String sdp) async {
    await pc.setRemoteDescription(RTCSessionDescription(tuneSdp(sdp, videoQuality), 'answer'));
    await _flush();
    await tuneSenders();
  }

  /// Lets the camera send at the full quality chosen, and keep its picture
  /// size rather than drop it when the network is busy for a moment.
  Future<void> tuneSenders() async {
    final q = videoQuality;
    try {
      for (final s in await pc.getSenders()) {
        if (s.track?.kind != 'video') continue;
        final p = s.parameters;
        final enc = p.encodings ?? [];
        if (enc.isEmpty) enc.add(RTCRtpEncoding());
        for (final e in enc) {
          e.maxBitrate = q.maxKbps * 1000;
          e.minBitrate = q.minKbps * 1000;
          e.maxFramerate = q.fps;
          e.scaleResolutionDownBy = 1.0;
        }
        p.encodings = enc;
        p.degradationPreference = RTCDegradationPreference.MAINTAIN_RESOLUTION;
        await s.setParameters(p);
      }
    } catch (e) {
      // Older devices may refuse some of these; the call works without them.
    }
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
