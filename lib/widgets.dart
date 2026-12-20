import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Brand colors: deep indigo with a coral "on air" accent.
const brand = Color(0xFF4338CA);
const brandLight = Color(0xFF7C6CF2);
const brandDeep = Color(0xFF1E1B4B);
const coral = Color(0xFFFF6B4A);
const live = Color(0xFF22C55E);

const brandGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [brandDeep, brand, brandLight],
  stops: [0, 0.55, 1],
);

/// Soft circles drawn over the brand gradient in bars and headers.
class Bubbles extends CustomPainter {
  const Bubbles();

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = Colors.white.withValues(alpha: 0.07);
    canvas.drawCircle(Offset(size.width * 0.9, size.height * 0.1), size.height * 0.7, p);
    canvas.drawCircle(Offset(size.width * 0.08, size.height * 1.05), size.height * 0.55, p);
    p.style = PaintingStyle.stroke;
    p.strokeWidth = 1.4;
    for (var i = 1; i <= 3; i++) {
      canvas.drawCircle(Offset(size.width * 0.72, size.height * 0.4), size.height * 0.22 * i, p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class BrandBar extends AppBar {
  BrandBar({super.key, super.title, super.actions, super.bottom, super.leading})
      : super(
          foregroundColor: Colors.white,
          backgroundColor: Colors.transparent,
          systemOverlayStyle: SystemUiOverlayStyle.light,
          flexibleSpace: const SizedBox.expand(
              child: DecoratedBox(
                  decoration: BoxDecoration(gradient: brandGradient), child: CustomPaint(painter: Bubbles()))),
        );
}

void toast(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating));
}

/// A color for someone without a picture, the same for the same name.
Color colorFor(String key) {
  const palette = [
    Color(0xFF4338CA), Color(0xFF0E7490), Color(0xFFB45309), Color(0xFF7C3AED), //
    Color(0xFF0F766E), Color(0xFFBE185D), Color(0xFF1D4ED8), Color(0xFF15803D),
  ];
  var h = 0;
  for (final c in key.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return palette[h % palette.length];
}

/// Up to two initials of [name].
String initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  String first(String s) {
    // Arabic "al-" (ال) is skipped: "البوابة" gives ب, not ا.
    if (s.startsWith('ال') && s.runes.length > 3) s = s.substring(2);
    return String.fromCharCode(s.runes.first);
  }

  return parts.length == 1 ? first(parts[0]) : '${first(parts[0])}${first(parts.last)}';
}

/// A round profile picture, or initials on a color when there is none.
/// [ring] draws a colored ring around it (green while the person talks).
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.name, this.bytes, this.size = 48, this.ring, this.badge});
  final String name;
  final Uint8List? bytes;
  final double size;
  final Color? ring;
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    final inner = bytes != null
        ? ClipOval(
            child: Image.memory(bytes!,
                width: size,
                height: size,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, __, ___) => _letters()))
        : _letters();
    Widget w = inner;
    if (ring != null) {
      w = Container(
        padding: EdgeInsets.all(size * 0.05),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: ring!, width: max(2, size * 0.05)),
          boxShadow: [BoxShadow(color: ring!.withValues(alpha: 0.45), blurRadius: size * 0.25)],
        ),
        child: inner,
      );
    }
    if (badge == null) return w;
    return Stack(clipBehavior: Clip.none, children: [w, PositionedDirectional(end: -2, bottom: -2, child: badge!)]);
  }

  Widget _letters() {
    final c = colorFor(name);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
            begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.lerp(c, Colors.white, 0.25)!, c]),
      ),
      child: Text(initials(name).toUpperCase(),
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: size * 0.38, height: 1.1)),
    );
  }
}

/// A small dot showing someone is reachable (green) or busy (amber).
class StatusDot extends StatelessWidget {
  const StatusDot({super.key, this.color = live, this.size = 14});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: Theme.of(context).colorScheme.surface, width: 2.5),
        ),
      );
}

/// A round, softly tinted badge with an icon.
class IconBadge extends StatelessWidget {
  const IconBadge(this.icon, this.color, {super.key, this.size = 44});
  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [color, Color.lerp(color, Colors.white, 0.35)!],
          ),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, color: Colors.white, size: size * 0.55),
      );
}

/// The big round push-to-talk button. Pulses while [on].
class TalkButton extends StatefulWidget {
  const TalkButton(
      {super.key,
      required this.on,
      required this.onDown,
      required this.onUp,
      this.size = 168,
      this.enabled = true,
      this.label = ''});
  final bool on;
  final bool enabled;
  final VoidCallback onDown;
  final VoidCallback onUp;
  final double size;
  final String label;

  @override
  State<TalkButton> createState() => _TalkButtonState();
}

class _TalkButtonState extends State<TalkButton> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
  bool _down = false;

  @override
  void didUpdateWidget(covariant TalkButton old) {
    super.didUpdateWidget(old);
    if (widget.on && !_pulse.isAnimating) _pulse.repeat();
    if (!widget.on && _pulse.isAnimating) _pulse.reset();
  }

  @override
  void initState() {
    super.initState();
    if (widget.on) _pulse.repeat();
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  void _start() {
    if (!widget.enabled || _down) return;
    _down = true;
    HapticFeedback.mediumImpact();
    widget.onDown();
  }

  void _end() {
    if (!_down) return;
    _down = false;
    HapticFeedback.lightImpact();
    widget.onUp();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    final on = widget.on;
    return Semantics(
      button: true,
      label: widget.label,
      child: Listener(
        onPointerDown: (_) => _start(),
        onPointerUp: (_) => _end(),
        onPointerCancel: (_) => _end(),
        child: SizedBox(
          width: s * 1.35,
          height: s * 1.35,
          child: AnimatedBuilder(
            animation: _pulse,
            builder: (context, child) => CustomPaint(
              painter: _Rings(on ? _pulse.value : 0, on ? coral : brand),
              child: child,
            ),
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: on ? s * 1.04 : s,
                height: on ? s * 1.04 : s,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: !widget.enabled
                        ? [Colors.grey.shade400, Colors.grey.shade600]
                        : on
                            ? [const Color(0xFFFF8A65), coral, const Color(0xFFE5483A)]
                            : [brandLight, brand, brandDeep],
                  ),
                  boxShadow: [
                    BoxShadow(
                        color: (on ? coral : brand).withValues(alpha: 0.45),
                        blurRadius: on ? 36 : 22,
                        offset: const Offset(0, 8)),
                  ],
                  border: Border.all(color: Colors.white.withValues(alpha: 0.9), width: 5),
                ),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(on ? Icons.mic_rounded : Icons.mic_none_rounded, color: Colors.white, size: s * 0.36),
                  if (widget.label.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text(widget.label,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: s * 0.085)),
                    ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Rings extends CustomPainter {
  _Rings(this.t, this.color);
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r0 = size.width / 2.7;
    final p = Paint()..style = PaintingStyle.stroke;
    if (t == 0) {
      p
        ..color = color.withValues(alpha: 0.12)
        ..strokeWidth = 10;
      canvas.drawCircle(c, r0 + 12, p);
      return;
    }
    for (var i = 0; i < 2; i++) {
      final v = (t + i * 0.5) % 1;
      p
        ..color = color.withValues(alpha: (1 - v) * 0.5)
        ..strokeWidth = 6;
      canvas.drawCircle(c, r0 + v * size.width * 0.14, p);
    }
  }

  @override
  bool shouldRepaint(covariant _Rings old) => old.t != t || old.color != color;
}

/// A section title in settings and lists.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(20, 22, 16, 8),
        child: Row(children: [
          Expanded(
            child: Text(text,
                style: TextStyle(
                    color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w700, letterSpacing: 0.2)),
          ),
          if (trailing != null) trailing!,
        ]),
      );
}
