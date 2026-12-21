import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../engine/intercom.dart';
import '../engine/rtc.dart';
import '../photo.dart';
import '../prefs.dart';
import '../strings.dart';
import '../system.dart';
import '../update_check.dart';
import '../updater.dart';
import '../widgets.dart';

bool get _android => !kIsWeb && Platform.isAndroid;
bool get _desktop => !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

const repoUrl = 'https://github.com/Quantum-Billing-Company/intercom';
const siteUrl = 'https://quantum-billing-company.github.io/intercom/';
String get billingUrl => appLang == 'ar' ? 'https://www.quantum-billing.com/ar/' : 'https://www.quantum-billing.com/en';

Future<void> _open(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Future<void> _audio(String key, bool v) async {
    await prefs.set(key, v);
    // New echo or noise settings take effect on a fresh microphone.
    await intercom.talk.reopenMic();
  }

  Future<void> _background(bool v) async {
    if (v && _android) {
      final ok = await System.permissions(['mic', 'notifications']);
      if (!ok && mounted) toast(context, tr('notify_needed'));
    }
    await prefs.set('background', v);
    await intercom.applyBackground();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([prefs, intercom]),
      builder: (context, _) => Scaffold(
        appBar: BrandBar(title: Text(tr('settings'))),
        body: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
          SectionTitle(tr('profile')),
          ListTile(
            leading: Avatar(name: prefs.name, bytes: prefs.avatar, size: 48),
            title: Text(prefs.name, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(tr('edit_profile')),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ProfileScreen())),
          ),
          ListTile(
            leading: const Icon(Icons.translate_rounded),
            title: Text(tr('language')),
            trailing: SegmentedButton<String>(
              segments: [for (final l in S.langs) ButtonSegment(value: l, label: Text(S.names[l]!))],
              selected: {appLang},
              showSelectedIcon: false,
              onSelectionChanged: (s) async {
                await prefs.set('lang', s.first);
                await intercom.applyBackground();
              },
            ),
          ),
          SectionTitle(tr('sound')),
          SwitchListTile(
            secondary: const Icon(Icons.surround_sound_rounded),
            title: Text(tr('aec')),
            subtitle: Text(tr('aec_hint')),
            value: prefs.echoCancel,
            onChanged: (v) => _audio('aec', v),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.noise_aware_rounded),
            title: Text(tr('ns')),
            subtitle: Text(tr('ns_hint')),
            value: prefs.noiseSuppress,
            onChanged: (v) => _audio('ns', v),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.graphic_eq_rounded),
            title: Text(tr('agc')),
            subtitle: Text(tr('agc_hint')),
            value: prefs.autoGain,
            onChanged: (v) => _audio('agc', v),
          ),
          if (_android)
            SwitchListTile(
              secondary: const Icon(Icons.volume_up_rounded),
              title: Text(tr('speaker_default')),
              subtitle: Text(tr('speaker_default_hint')),
              value: prefs.speaker,
              onChanged: (v) async {
                await prefs.set('speaker', v);
                await intercom.talk.applySpeaker();
              },
            ),
          SwitchListTile(
            secondary: const Icon(Icons.notifications_active_outlined),
            title: Text(tr('beeps')),
            subtitle: Text(tr('beeps_hint')),
            value: prefs.beeps,
            onChanged: (v) => prefs.set('beeps', v),
          ),
          SectionTitle(tr('talk')),
          if (_android || _desktop)
            SwitchListTile(
              secondary: const Icon(Icons.keyboard_rounded),
              title: Text(tr(_android ? 'keys_talk_android' : 'keys_talk_desktop')),
              subtitle: Text(tr('keys_talk_hint')),
              value: prefs.keysTalk,
              onChanged: (v) async {
                await prefs.set('keys_talk', v);
                await System.talkKeys(v);
              },
            ),
          SwitchListTile(
            secondary: const Icon(Icons.record_voice_over_rounded),
            title: Text(tr('open_mic')),
            subtitle: Text(tr('open_mic_hint')),
            value: prefs.openMic,
            onChanged: (v) async {
              await prefs.set('open_mic', v);
              intercom.talk.openMicChanged();
            },
          ),
          SectionTitle(tr('calls')),
          SwitchListTile(
            secondary: const Icon(Icons.phone_callback_rounded),
            title: Text(tr('auto_answer')),
            subtitle: Text(tr('auto_answer_hint')),
            value: prefs.autoAnswer,
            onChanged: (v) => prefs.set('auto_answer', v),
          ),
          ListTile(
            leading: const Icon(Icons.hd_rounded),
            title: Text(tr('video_quality')),
            subtitle: Text(tr('video_${VideoQuality.of(prefs.video).key}')),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(72, 0, 20, 8),
            child: SegmentedButton<String>(
              segments: [
                ButtonSegment(value: 'sd', label: Text(tr('video_sd_short'))),
                ButtonSegment(value: 'hd', label: Text(tr('video_hd_short'))),
                ButtonSegment(value: 'fhd', label: Text(tr('video_fhd_short'))),
              ],
              selected: {VideoQuality.of(prefs.video).key},
              showSelectedIcon: false,
              onSelectionChanged: (s) => prefs.set('video', s.first),
            ),
          ),
          SectionTitle(tr('background')),
          if (_android) ...[
            SwitchListTile(
              secondary: const Icon(Icons.nightlight_round),
              title: Text(tr('bg_switch')),
              subtitle: Text(tr('bg_hint')),
              value: prefs.background,
              onChanged: _background,
            ),
            ListTile(
              leading: const Icon(Icons.battery_saver_rounded),
              title: Text(tr('bg_battery')),
              subtitle: Text(tr('bg_battery_hint')),
              trailing: const Icon(Icons.open_in_new_rounded),
              onTap: System.batterySettings,
            ),
          ] else
            ListTile(leading: const Icon(Icons.minimize_rounded), title: Text(tr('bg_desktop'))),
          SectionTitle(tr('network')),
          ListTile(
            leading: const Icon(Icons.router_rounded),
            title: Text(tr('this_device')),
            subtitle: Text(
              intercom.addresses.isEmpty
                  ? tr('no_wifi')
                  : intercom.addresses.map((a) => intercom.hub.port == 0 ? a : '$a:${intercom.hub.port}').join('\n'),
              textDirection: TextDirection.ltr,
              textAlign: appRtl ? TextAlign.right : TextAlign.left,
            ),
          ),
          if (prefs.extraHosts.isNotEmpty)
            ListTile(
              leading: const Icon(Icons.lan_rounded),
              title: Text(tr('extra_hosts')),
              subtitle: Text(tr('extra_hosts_hint')),
            ),
          for (final h in prefs.extraHosts)
            ListTile(
              contentPadding: const EdgeInsetsDirectional.only(start: 72, end: 12),
              title: Text(h, textDirection: TextDirection.ltr, textAlign: appRtl ? TextAlign.right : TextAlign.left),
              trailing: IconButton(
                tooltip: tr('remove'),
                icon: const Icon(Icons.close_rounded),
                onPressed: () => intercom.removeExtra(h),
              ),
            ),
          if (!kIsWeb && Platform.isWindows)
            ListTile(
              leading: const Icon(Icons.shield_rounded),
              title: Text(tr('firewall')),
              subtitle: Text(tr('firewall_hint')),
              onTap: () async {
                final ok = await System.allowFirewall();
                if (context.mounted) toast(context, tr(ok ? 'firewall_done' : 'firewall_failed'));
              },
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(72, 0, 20, 4),
            child: Text(tr('network_hint'), style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13)),
          ),
          SectionTitle(tr('about')),
          ListTile(
            leading: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.asset('assets/icon/icon.png', width: 40, height: 40)),
            title: FutureBuilder<PackageInfo>(
              future: PackageInfo.fromPlatform(),
              builder: (_, v) => Text('${tr('app')} ${v.data?.version ?? ''}'),
            ),
            subtitle: Text(tr('license')),
          ),
          ListTile(
            leading: const Icon(Icons.business_rounded),
            title: Text(tr('made_by')),
            subtitle: const Text('quantum-billing.com'),
            onTap: () => _open(billingUrl),
          ),
          ListTile(
            leading: const Icon(Icons.code_rounded),
            title: Text(tr('source')),
            subtitle: const Text('github.com/Quantum-Billing-Company/intercom'),
            onTap: () => _open(repoUrl),
          ),
          ListTile(
            leading: const Icon(Icons.privacy_tip_outlined),
            title: Text(tr('privacy')),
            onTap: () => _open('${siteUrl}privacy.html'),
          ),
          ListTile(
            leading: const Icon(Icons.open_in_new_rounded),
            title: Text(tr('more_need')),
            subtitle: Text(tr('more_from_us')),
            onTap: () => _open(billingUrl),
          ),
          if (Updater.supported)
            ListTile(
              leading: const Icon(Icons.system_update_rounded),
              title: Text(tr('check_updates')),
              onTap: () => checkForUpdates(context),
            ),
        ]),
      ),
    );
  }
}

/// Change the name and the picture others see.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _name = TextEditingController(text: prefs.name);
  Uint8List? _photo = prefs.avatar;
  bool _photoChanged = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final p = await pickPhoto(context, hasPhoto: _photo != null);
    if (p == null || !mounted) return;
    setState(() {
      _photo = p.isEmpty ? null : p;
      _photoChanged = true;
    });
  }

  Future<void> _save() async {
    final n = _name.text.trim();
    if (n.isEmpty) return;
    if (_photoChanged) await prefs.setAvatar(_photo);
    await prefs.set('name', n);
    intercom.profileChanged();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: BrandBar(title: Text(tr('profile')), actions: [
        TextButton(
            onPressed: _save,
            child: Text(tr('save'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
      ]),
      body: ListView(padding: const EdgeInsets.all(24), children: [
        Center(
          child: GestureDetector(
            onTap: _pick,
            child: Avatar(
              name: _name.text,
              bytes: _photo,
              size: 128,
              badge: Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                    color: coral, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3)),
                child: const Icon(Icons.photo_camera_rounded, color: Colors.white, size: 22),
              ),
            ),
          ),
        ),
        Center(child: TextButton(onPressed: _pick, child: Text(_photo == null ? tr('add_photo') : tr('photo')))),
        const SizedBox(height: 12),
        TextField(
          controller: _name,
          maxLength: 40,
          textCapitalization: TextCapitalization.words,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _save(),
          decoration: InputDecoration(
            labelText: tr('your_name'),
            helperText: tr('name_hint'),
            prefixIcon: const Icon(Icons.person_rounded),
            counterText: '',
          ),
        ),
        const SizedBox(height: 20),
        FilledButton(onPressed: _name.text.trim().isEmpty ? null : _save, child: Text(tr('save'))),
      ]),
    );
  }
}
