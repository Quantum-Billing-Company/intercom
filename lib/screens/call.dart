import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../engine/calls.dart';
import '../engine/intercom.dart';
import '../strings.dart';
import '../widgets.dart';

/// The call screen: ringing, the call itself with video if any, and a
/// moment to show how it ended. Closes itself when the call is over.
class CallScreen extends StatefulWidget {
  const CallScreen({super.key});

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  Timer? _tick;
  bool _closing = false;

  Calls get calls => intercom.calls;

  @override
  void initState() {
    super.initState();
    calls.addListener(_changed);
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (calls.state == CallState.connected && mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    calls.removeListener(_changed);
    _tick?.cancel();
    super.dispose();
  }

  void _changed() {
    if (calls.state == CallState.idle && !_closing && mounted) {
      _closing = true;
      Navigator.of(context).pop();
      return;
    }
    if (mounted) setState(() {});
  }

  String _status() {
    final name = calls.peer?.name ?? '';
    switch (calls.state) {
      case CallState.outgoing:
        return tr('calling');
      case CallState.incoming:
        return tr(calls.video ? 'incoming_video' : 'incoming_audio');
      case CallState.connecting:
        return tr('connecting');
      case CallState.connected:
        final d = DateTime.now().difference(calls.since ?? DateTime.now());
        final m = d.inMinutes.toString().padLeft(2, '0');
        final s = (d.inSeconds % 60).toString().padLeft(2, '0');
        return d.inHours > 0 ? '${d.inHours}:$m:$s' : '$m:$s';
      case CallState.ended:
        return tr('end_${calls.endReason.isEmpty ? 'ended' : calls.endReason}').replaceAll('{name}', name);
      case CallState.idle:
        return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = calls.peer;
    final video = calls.video;
    final remoteVideo =
        video && (calls.demoRemote != null || calls.hasRemoteVideo) && calls.state == CallState.connected;
    final showLocal = video &&
        !calls.cameraOff &&
        (calls.localView != null || calls.demoLocal != null) &&
        calls.state != CallState.ended;
    final t = Theme.of(context).textTheme;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: PopScope(
        canPop: !calls.active,
        child: Scaffold(
          backgroundColor: brandDeep,
          body: Stack(fit: StackFit.expand, children: [
            if (remoteVideo)
              calls.demoRemote != null
                  ? Image.asset(calls.demoRemote!, fit: BoxFit.cover)
                  : RTCVideoView(calls.remoteView!,
                      objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover, filterQuality: FilterQuality.medium)
            else if (video && showLocal && calls.state != CallState.connected)
              // While ringing, your own camera fills the screen, as on a phone call.
              _localView(fill: true)
            else
              const DecoratedBox(
                decoration: BoxDecoration(gradient: brandGradient),
                child: CustomPaint(painter: _CallRings()),
              ),
            if (remoteVideo || (video && showLocal))
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x99000000), Colors.transparent, Colors.transparent, Color(0xAA000000)],
                    stops: [0, 0.25, 0.65, 1],
                  ),
                ),
              ),
            SafeArea(
              child: Column(children: [
                const SizedBox(height: 24),
                if (!remoteVideo) ...[
                  const SizedBox(height: 32),
                  Avatar(name: p?.name ?? '', bytes: p?.avatar, size: 148, ring: Colors.white.withValues(alpha: 0.8)),
                  const SizedBox(height: 22),
                ],
                Text(p?.name ?? '',
                    textAlign: TextAlign.center,
                    style:
                        t.headlineMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w800, shadows: _shadow)),
                const SizedBox(height: 4),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(video ? Icons.videocam_rounded : Icons.call_rounded, color: Colors.white70, size: 18),
                  const SizedBox(width: 6),
                  Text(_status(),
                      style:
                          t.titleMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w600, shadows: _shadow)),
                ]),
                const Spacer(),
                _controls(),
                const SizedBox(height: 28),
              ]),
            ),
            if (showLocal && (calls.state == CallState.connected || remoteVideo))
              PositionedDirectional(
                top: MediaQuery.paddingOf(context).top + 16,
                end: 16,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    width: 112,
                    height: 160,
                    decoration: BoxDecoration(
                        border: Border.all(color: Colors.white54, width: 2), borderRadius: BorderRadius.circular(18)),
                    child: _localView(),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }

  Widget _localView({bool fill = false}) {
    if (calls.demoLocal != null) return Image.asset(calls.demoLocal!, fit: BoxFit.cover);
    return RTCVideoView(calls.localView!,
        mirror: calls.frontCamera,
        objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
        filterQuality: FilterQuality.medium);
  }

  Widget _controls() {
    switch (calls.state) {
      case CallState.incoming:
        return Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
          _RoundButton(
              icon: Icons.call_end_rounded,
              label: tr('decline'),
              color: const Color(0xFFE53935),
              onTap: calls.decline,
              big: true),
          _RoundButton(
              icon: calls.video ? Icons.videocam_rounded : Icons.call_rounded,
              label: tr('answer'),
              color: live,
              onTap: calls.accept,
              big: true),
        ]);
      case CallState.ended:
        return const SizedBox(height: 96);
      default:
        return Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 14, children: [
          _RoundButton(
            icon: calls.muted ? Icons.mic_off_rounded : Icons.mic_rounded,
            label: calls.muted ? tr('unmute') : tr('mute'),
            selected: calls.muted,
            onTap: calls.toggleMute,
          ),
          _RoundButton(
            icon: calls.speaker ? Icons.volume_up_rounded : Icons.hearing_rounded,
            label: tr('speaker'),
            selected: calls.speaker,
            onTap: calls.toggleSpeaker,
          ),
          if (calls.video) ...[
            _RoundButton(
              icon: calls.cameraOff ? Icons.videocam_off_rounded : Icons.videocam_rounded,
              label: calls.cameraOff ? tr('camera_off') : tr('camera'),
              selected: calls.cameraOff,
              onTap: calls.toggleCamera,
            ),
            _RoundButton(icon: Icons.cameraswitch_rounded, label: tr('flip'), onTap: calls.switchCamera),
          ],
          _RoundButton(
              icon: Icons.call_end_rounded, label: tr('end_call'), color: const Color(0xFFE53935), onTap: calls.hangUp),
        ]);
    }
  }
}

const _shadow = [Shadow(color: Color(0xAA000000), blurRadius: 10, offset: Offset(0, 1))];

class _RoundButton extends StatelessWidget {
  const _RoundButton(
      {required this.icon,
      required this.label,
      required this.onTap,
      this.color,
      this.selected = false,
      this.big = false});
  final IconData icon;
  final String label;
  final Future<void> Function() onTap;
  final Color? color;
  final bool selected;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final s = big ? 78.0 : 62.0;
    final bg = color ?? (selected ? Colors.white : Colors.white.withValues(alpha: 0.18));
    final fg = color != null ? Colors.white : (selected ? brandDeep : Colors.white);
    return SizedBox(
      width: big ? 110 : 68,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Material(
          color: bg,
          shape: const CircleBorder(),
          elevation: color != null ? 6 : 0,
          shadowColor: color,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () {
              HapticFeedback.selectionClick();
              onTap();
            },
            child: SizedBox(width: s, height: s, child: Icon(icon, color: fg, size: s * 0.45)),
          ),
        ),
        const SizedBox(height: 6),
        Text(label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
      ]),
    );
  }
}

class _CallRings extends CustomPainter {
  const _CallRings();

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height * 0.3);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (var i = 1; i <= 5; i++) {
      p.color = Colors.white.withValues(alpha: 0.12 - i * 0.018);
      canvas.drawCircle(c, 70.0 + i * 46, p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
