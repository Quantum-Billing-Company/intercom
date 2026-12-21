// Store and website screenshots: a demo team on the same Wi-Fi, the channel,
// calls and settings. Run by .github/workflows/screenshots.yml with
// --dart-define=SHOT_LANG=en or ar. Nothing goes on the network.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:quantum_intercom/demo.dart';
import 'package:quantum_intercom/engine/calls.dart';
import 'package:quantum_intercom/engine/intercom.dart';
import 'package:quantum_intercom/main.dart';
import 'package:quantum_intercom/prefs.dart';
import 'package:quantum_intercom/screens/home.dart';
import 'package:quantum_intercom/screens/onboarding.dart';
import 'package:quantum_intercom/screens/settings.dart';
import 'package:quantum_intercom/strings.dart';
import 'package:quantum_intercom/update_check.dart';

const lang = String.fromEnvironment('SHOT_LANG', defaultValue: 'en');

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('store screens $lang', (t) async {
    startNetwork = false;
    final dir = Directory('${(await getTemporaryDirectory()).path}/shots_$lang');
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    Prefs.overrideDir = dir.path;
    await prefs.load();
    final people = await Demo.load(lang);
    intercom.talk.demo(talking: [people['omar']!.id]);

    await t.pumpWidget(const IntercomApp());
    await binding.convertFlutterSurfaceToImage();

    Future<void> settle([int n = 16]) async {
      for (var i = 0; i < n; i++) {
        await t.pump(const Duration(milliseconds: 150));
      }
    }

    var n = 0;
    Future<void> shot(String name) async {
      await settle();
      n++;
      await binding.takeScreenshot('${lang}_${n.toString().padLeft(2, '0')}_$name');
    }

    Future<void> home() async {
      navKey.currentState?.popUntil((r) => r.isFirst);
      await settle();
    }

    await shot('home');

    // You talking to the channel.
    intercom.talk.demo(reset: true);
    intercom.talk.press();
    await shot('talking');
    intercom.talk.release();

    // The channel picker.
    final ch = find.text(tr('channel_n').replaceAll('{n}', '1'));
    if (ch.evaluate().isNotEmpty) {
      await t.tap(ch.first);
      await shot('channels');
      await home();
    }

    intercom.calls.demo(people['youssef']!, CallState.incoming, withVideo: true, local: 'assets/demo/video_local.jpg');
    await shot('incoming');
    intercom.calls.demo(people['omar']!, CallState.connected,
        withVideo: true, remote: 'assets/demo/video_remote.jpg', local: 'assets/demo/video_local.jpg');
    await shot('video_call');
    intercom.calls.demo(people['khalid']!, CallState.connected);
    await shot('voice_call');
    intercom.calls.clearDemo();
    await home();

    navKey.currentState?.push(MaterialPageRoute(builder: (_) => const OnboardingScreen()));
    await shot('setup');
    await home();

    navKey.currentState?.push(MaterialPageRoute(builder: (_) => const SettingsScreen()));
    await shot('settings');
    await home();
  });
}
