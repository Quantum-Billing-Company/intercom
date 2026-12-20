import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../photo.dart';
import '../prefs.dart';
import '../strings.dart';
import '../widgets.dart';

/// The one setup screen: a name, a picture if you like, and go.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _name = TextEditingController(text: prefs.name);
  Uint8List? _photo = prefs.avatar;
  bool _tried = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final p = await pickPhoto(context, hasPhoto: _photo != null);
    if (p == null || !mounted) return;
    setState(() => _photo = p.isEmpty ? null : p);
  }

  Future<void> _start() async {
    final n = _name.text.trim();
    if (n.isEmpty) {
      setState(() => _tried = true);
      return;
    }
    await prefs.setAvatar(_photo);
    await prefs.setAll({'name': n, 'onboarded': true, if (prefs.lang.isEmpty) 'lang': appLang});
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final empty = _tried && _name.text.trim().isEmpty;
    return Scaffold(
      body: Column(children: [
        Container(
          width: double.infinity,
          decoration: const BoxDecoration(gradient: brandGradient),
          child: CustomPaint(
            painter: const Bubbles(),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 36),
                child: Column(children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(22),
                    child: Image.asset('assets/icon/icon.png', width: 76, height: 76),
                  ),
                  const SizedBox(height: 16),
                  Text(tr('welcome'),
                      textAlign: TextAlign.center,
                      style: t.headlineSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 8),
                  Text(tr('welcome_sub'),
                      textAlign: TextAlign.center,
                      style: t.bodyLarge?.copyWith(color: Colors.white.withValues(alpha: 0.88))),
                ]),
              ),
            ),
          ),
        ),
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(children: [
                  GestureDetector(
                    onTap: _pick,
                    child: Avatar(
                      name: _name.text.isEmpty ? '+' : _name.text,
                      bytes: _photo,
                      size: 118,
                      badge: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                            color: coral, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3)),
                        child: const Icon(Icons.photo_camera_rounded, color: Colors.white, size: 20),
                      ),
                    ),
                  ),
                  TextButton(onPressed: _pick, child: Text(_photo == null ? tr('add_photo') : tr('photo'))),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _name,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.done,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _start(),
                    maxLength: 40,
                    decoration: InputDecoration(
                      labelText: tr('your_name'),
                      helperText: tr('name_hint'),
                      errorText: empty ? tr('name_needed') : null,
                      prefixIcon: const Icon(Icons.person_rounded),
                      counterText: '',
                    ),
                  ),
                  const SizedBox(height: 18),
                  SegmentedButton<String>(
                    segments: [for (final l in S.langs) ButtonSegment(value: l, label: Text(S.names[l]!))],
                    selected: {appLang},
                    onSelectionChanged: (s) => prefs.set('lang', s.first),
                    showSelectedIcon: false,
                  ),
                  const SizedBox(height: 26),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _start,
                      icon: const Icon(Icons.wifi_tethering_rounded),
                      label: Text(tr('start')),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}
