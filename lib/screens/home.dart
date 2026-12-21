import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../engine/intercom.dart';
import '../net/discovery.dart';
import '../net/protocol.dart';
import '../prefs.dart';
import '../strings.dart';
import '../system.dart';
import '../widgets.dart';
import 'call.dart';
import 'settings.dart';

/// False in tests and screenshots: the screens run without the network.
bool startNetwork = true;

bool get _android => !kIsWeb && Platform.isAndroid;
bool get _desktop => !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  bool _callOpen = false;
  bool _spaceDown = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    intercom.calls.addListener(_onCall);
    System.onTalkKey = (down) => down ? intercom.talk.press() : intercom.talk.release();
    HardwareKeyboard.instance.addHandler(_onKey);
    if (startNetwork) _startUp();
    WidgetsBinding.instance.addPostFrameCallback((_) => _onCall());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    intercom.calls.removeListener(_onCall);
    HardwareKeyboard.instance.removeHandler(_onKey);
    System.onTalkKey = null;
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      intercom.refreshAddresses();
      System.talkKeys(prefs.keysTalk && !intercom.calls.active);
    } else if (state == AppLifecycleState.paused) {
      // Not talking with the screen off unless open mic is on.
      intercom.talk.release();
    }
  }

  Future<void> _startUp() async {
    await System.permissions(['mic', 'lan', if (prefs.background) 'notifications']);
    await intercom.start();
    System.talkKeys(prefs.keysTalk);
  }

  /// The space bar talks on a desktop, unless typing in a text field.
  bool _onKey(KeyEvent e) {
    if (!_desktop || !prefs.keysTalk || e.logicalKey != LogicalKeyboardKey.space) return false;
    final focus = FocusManager.instance.primaryFocus?.context?.widget;
    if (focus is EditableText) return false;
    if (ModalRoute.of(context)?.isCurrent != true) return false;
    if (e is KeyDownEvent && !_spaceDown) {
      _spaceDown = true;
      intercom.talk.press();
    } else if (e is KeyUpEvent) {
      _spaceDown = false;
      intercom.talk.release();
    }
    return true;
  }

  void _onCall() {
    final c = intercom.calls;
    if (c.active && !_callOpen && mounted) {
      _callOpen = true;
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CallScreen())).then((_) => _callOpen = false);
    }
  }

  Future<void> _addByAddress() async {
    final ctl = TextEditingController();
    final v = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('add_by_address')),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('add_by_address_hint')),
          const SizedBox(height: 14),
          TextField(
            controller: ctl,
            autofocus: true,
            keyboardType: TextInputType.url,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(labelText: tr('address'), hintText: '192.168.1.20'),
            onSubmitted: (s) => Navigator.pop(c, s),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, ctl.text), child: Text(tr('add'))),
        ],
      ),
    );
    if (v == null || v.trim().isEmpty || !mounted) return;
    final (r, p, n) = await intercom.addAddress(v);
    if (!mounted) return;
    final a = v.trim();
    toast(
      context,
      n > 1
          ? tr('range_added').replaceAll('{a}', a).replaceAll('{n}', '$n')
          : switch (r) {
              AddResult.added => tr('added').replaceAll('{name}', p?.name ?? a),
              AddResult.refused => tr('add_refused').replaceAll('{a}', a),
              AddResult.notApp => tr('add_not_app').replaceAll('{a}', a),
              AddResult.badAddress => tr('add_bad').replaceAll('{a}', a),
              AddResult.noAnswer => tr('add_no_answer').replaceAll('{a}', a),
            },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([intercom, intercom.directory, intercom.talk, intercom.calls, prefs]),
      builder: (context, _) => PopScope(
        // With the background setting on, Back hides the app instead of closing it.
        canPop: !(_android && prefs.background),
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) System.moveToBack();
        },
        child: Scaffold(
          body: Column(children: [
            _Header(
                onSettings: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen()))),
            Expanded(
              child: LayoutBuilder(builder: (context, box) {
                final wide = box.maxWidth >= 860;
                final channel = _ChannelCard(wide: wide);
                final nearby = _Nearby(onAdd: _addByAddress);
                if (wide) {
                  return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SizedBox(
                      width: 430,
                      child: ListView(padding: const EdgeInsets.fromLTRB(20, 20, 10, 24), children: [channel]),
                    ),
                    Expanded(
                      child: ListView(padding: const EdgeInsets.fromLTRB(10, 4, 20, 96), children: [nearby]),
                    ),
                  ]);
                }
                return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 96), children: [channel, nearby]);
              }),
            ),
          ]),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: _addByAddress,
            icon: const Icon(Icons.add_link_rounded),
            label: Text(tr('add_by_address')),
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.onSettings});
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final a = intercom.addresses;
    final t = Theme.of(context).textTheme;
    return Container(
      decoration: const BoxDecoration(
        gradient: brandGradient,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
        child: CustomPaint(
          painter: const Bubbles(),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 12, 8, 20),
              child: Row(children: [
                Avatar(name: prefs.name, bytes: prefs.avatar, size: 54, ring: Colors.white.withValues(alpha: 0.85)),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(prefs.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.titleLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
                    Row(children: [
                      Icon(a.isEmpty ? Icons.wifi_off_rounded : Icons.wifi_rounded,
                          size: 16, color: Colors.white.withValues(alpha: 0.85)),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          a.isEmpty ? tr('no_wifi') : tr('my_address').replaceAll('{a}', a.join(' · ')),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.bodyMedium?.copyWith(color: Colors.white.withValues(alpha: 0.85)),
                        ),
                      ),
                    ]),
                  ]),
                ),
                IconButton(
                  tooltip: tr('settings'),
                  onPressed: onSettings,
                  icon: const Icon(Icons.settings_rounded, color: Colors.white),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _ChannelCard extends StatelessWidget {
  const _ChannelCard({required this.wide});
  final bool wide;

  Future<void> _pick(BuildContext context) async {
    final ch = await showDialog<int>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('channel')),
        content: SizedBox(
          width: 320,
          child: GridView.count(
            crossAxisCount: 4,
            shrinkWrap: true,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            children: [
              for (var i = 1; i <= channelCount; i++)
                _ChannelChip(
                    n: i,
                    selected: i == prefs.channel,
                    people: intercom.directory.onChannel(i).length,
                    onTap: () => Navigator.pop(c, i)),
            ],
          ),
        ),
      ),
    );
    if (ch != null) {
      await intercom.talk.setChannel(ch);
      intercom.profileChanged();
    }
  }

  Future<void> _step(int d) async {
    var ch = prefs.channel + d;
    if (ch < 1) ch = channelCount;
    if (ch > channelCount) ch = 1;
    await intercom.talk.setChannel(ch);
    intercom.profileChanged();
  }

  @override
  Widget build(BuildContext context) {
    final talk = intercom.talk;
    final members = talk.members;
    final talkers = talk.talkers;
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final paused = talk.suspended;
    String status;
    Color statusColor = scheme.onSurfaceVariant;
    if (paused) {
      status = tr('channel_paused');
    } else if (talk.talking) {
      status = tr('talking_now');
      statusColor = coral;
    } else if (talkers.isNotEmpty) {
      status = talkers.length == 1
          ? tr('is_talking').replaceAll('{name}', talkers.first.name)
          : tr('are_talking').replaceAll('{names}', talkers.map((p) => p.name).join('، '));
      statusColor = live;
    } else if (prefs.openMic) {
      status = tr('open_mic_on');
      statusColor = coral;
    } else if (members.isEmpty) {
      status = tr('alone_on_channel');
    } else {
      status = tr('on_channel').replaceAll('{n}', '${members.length + 1}');
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(children: [
          Row(children: [
            const IconBadge(Icons.cell_tower_rounded, brand, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _pick(context),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Text(tr('channel_n').replaceAll('{n}', '${prefs.channel}'),
                        style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                    const Icon(Icons.arrow_drop_down_rounded),
                  ]),
                  Text(tr('channel_hint'), style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                ]),
              ),
            ),
            IconButton.filledTonal(onPressed: () => _step(-1), icon: const Icon(Icons.remove_rounded)),
            const SizedBox(width: 4),
            IconButton.filledTonal(onPressed: () => _step(1), icon: const Icon(Icons.add_rounded)),
          ]),
          const SizedBox(height: 14),
          SizedBox(
            height: 62,
            child: members.isEmpty
                ? Center(
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.radar_rounded, color: scheme.outline),
                      const SizedBox(width: 8),
                      Text(tr('looking'), style: TextStyle(color: scheme.outline)),
                    ]),
                  )
                : ListView(scrollDirection: Axis.horizontal, children: [
                    for (final p in members)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 10),
                        child: Tooltip(
                          message: p.name,
                          child: Opacity(
                            opacity: talk.isConnected(p.id) || !startNetwork ? 1 : 0.55,
                            child: Avatar(
                              name: p.name,
                              bytes: p.avatar,
                              size: 52,
                              ring: talkers.any((x) => x.id == p.id) ? live : null,
                            ),
                          ),
                        ),
                      ),
                  ]),
          ),
          const SizedBox(height: 8),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: Text(status,
                key: ValueKey(status),
                textAlign: TextAlign.center,
                style: t.titleMedium?.copyWith(color: statusColor, fontWeight: FontWeight.w700)),
          ),
          if (talk.micError && startNetwork)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(tr('mic_error'), textAlign: TextAlign.center, style: TextStyle(color: scheme.error)),
            ),
          const SizedBox(height: 4),
          TalkButton(
            on: talk.talking || (prefs.openMic && !paused),
            enabled: !paused,
            size: wide ? 190 : 168,
            label: talk.talking ? '' : tr('hold_to_talk'),
            onDown: talk.press,
            onUp: talk.release,
          ),
          SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            secondary: const Icon(Icons.record_voice_over_rounded),
            title: Text(tr('open_mic')),
            subtitle: Text(tr('open_mic_hint')),
            value: prefs.openMic,
            onChanged: (v) async {
              await prefs.set('open_mic', v);
              intercom.talk.openMicChanged();
            },
          ),
          if (prefs.keysTalk && (_android || _desktop))
            Text(tr(_android ? 'keys_hint_android' : 'keys_hint_desktop'),
                style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
        ]),
      ),
    );
  }
}

class _ChannelChip extends StatelessWidget {
  const _ChannelChip({required this.n, required this.selected, required this.people, required this.onTap});
  final int n;
  final bool selected;
  final int people;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected ? brand : scheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text('$n',
              style: TextStyle(
                  fontSize: 20, fontWeight: FontWeight.w800, color: selected ? Colors.white : scheme.onSurface)),
          if (people > 0)
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.person_rounded, size: 13, color: selected ? Colors.white70 : live),
              Text('$people', style: TextStyle(fontSize: 12, color: selected ? Colors.white70 : live)),
            ]),
        ]),
      ),
    );
  }
}

class _Nearby extends StatelessWidget {
  const _Nearby({required this.onAdd});
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final peers = intercom.directory.peers;
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionTitle(peers.isEmpty ? tr('nearby') : tr('nearby_n').replaceAll('{n}', '${peers.length}')),
      if (peers.isEmpty)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(children: [
              const _Radar(),
              const SizedBox(height: 14),
              Text(tr('looking'), style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(tr('looking_hint'), textAlign: TextAlign.center, style: TextStyle(color: scheme.onSurfaceVariant)),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                  onPressed: onAdd, icon: const Icon(Icons.add_link_rounded), label: Text(tr('add_by_address'))),
            ]),
          ),
        )
      else
        for (final p in peers) Padding(padding: const EdgeInsets.only(bottom: 10), child: _PeerTile(p)),
    ]);
  }
}

class _PeerTile extends StatelessWidget {
  const _PeerTile(this.p);
  final Peer p;

  String get _osName => switch (p.os) {
        'android' => 'Android',
        'windows' => 'Windows',
        'ios' => 'iPhone',
        'macos' => 'Mac',
        'linux' => 'Linux',
        _ => '',
      };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final talking = intercom.talk.talkers.any((x) => x.id == p.id);
    final sub = [
      if (p.busy) tr('in_call') else tr('channel_n').replaceAll('{n}', '${p.channel}'),
      if (_osName.isNotEmpty) _osName,
      p.address,
    ].join(' · ');
    final canCall = !p.busy && !intercom.calls.active;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(children: [
          Avatar(
            name: p.name,
            bytes: p.avatar,
            size: 52,
            ring: talking ? live : null,
            badge: StatusDot(color: p.busy ? const Color(0xFFF59E0B) : live),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              Text(talking ? tr('talking') : sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: talking ? live : scheme.onSurfaceVariant, fontSize: 13)),
            ]),
          ),
          IconButton.filledTonal(
            tooltip: tr('audio_call'),
            onPressed: canCall ? () => intercom.calls.start(p) : null,
            icon: const Icon(Icons.call_rounded),
          ),
          const SizedBox(width: 6),
          IconButton.filled(
            tooltip: tr('video_call'),
            style: IconButton.styleFrom(backgroundColor: brand),
            onPressed: canCall ? () => intercom.calls.start(p, withVideo: true) : null,
            icon: const Icon(Icons.videocam_rounded),
          ),
        ]),
      ),
    );
  }
}

/// A slowly turning radar while nobody has been found.
class _Radar extends StatefulWidget {
  const _Radar();

  @override
  State<_Radar> createState() => _RadarState();
}

class _RadarState extends State<_Radar> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 3));

  @override
  void initState() {
    super.initState();
    if (startNetwork) _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 96,
        height: 96,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, __) => CustomPaint(painter: _RadarPaint(_c.value)),
        ),
      );
}

class _RadarPaint extends CustomPainter {
  _RadarPaint(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (var i = 0; i < 3; i++) {
      final v = (t + i / 3) % 1;
      p.color = brand.withValues(alpha: (1 - v) * 0.6);
      canvas.drawCircle(c, r * (0.25 + v * 0.75), p);
    }
    canvas.drawCircle(c, r * 0.22, Paint()..color = brand);
    final icon = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(Icons.wifi_tethering_rounded.codePoint),
        style: TextStyle(
            fontFamily: Icons.wifi_tethering_rounded.fontFamily,
            package: Icons.wifi_tethering_rounded.fontPackage,
            fontSize: r * 0.28,
            color: Colors.white),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    icon.paint(canvas, c - Offset(icon.width / 2, icon.height / 2));
  }

  @override
  bool shouldRepaint(covariant _RadarPaint old) => old.t != t;
}
