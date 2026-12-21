// A screen recording for the Google Play foreground service declaration:
// the user turns on "Keep running in the background", talks on the channel,
// opens the mic and leaves the app; the service keeps the mic going with its
// notification. Run by .github/workflows/fgs-demo.yml, which records the
// screen and presses Home / opens the notifications when this test logs the
// FGS_* markers. Nothing here changes the app.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:quantum_intercom/engine/intercom.dart';
import 'package:quantum_intercom/main.dart';
import 'package:quantum_intercom/prefs.dart';
import 'package:quantum_intercom/screens/settings.dart';
import 'package:quantum_intercom/strings.dart';
import 'package:quantum_intercom/update_check.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('foreground service demo', (t) async {
    final dir = Directory('${(await getTemporaryDirectory()).path}/fgs_demo');
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    Prefs.overrideDir = dir.path;
    await prefs.load();
    await prefs.setAll({'name': 'Front desk', 'channel': 1});

    // Real time passes while the frames keep coming.
    Future<void> wait(double seconds) async {
      final end = DateTime.now().add(Duration(milliseconds: (seconds * 1000).round()));
      while (DateTime.now().isBefore(end)) {
        // No frames come while the app is behind another screen, so only
        // pump when it is in front.
        if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
          await t.pump(const Duration(milliseconds: 100));
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }

    Future<void> tapText(String text) async {
      final f = find.text(text);
      if (f.evaluate().isEmpty) {
        await t.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).last);
      }
      await t.ensureVisible(f.first);
      await wait(0.6);
      await t.tap(f.first);
    }

    debugPrint('FGS_START');
    await wait(4);
    await t.pumpWidget(const IntercomApp());
    await wait(3);
    await tapText(tr('start')); // first start: the name is filled in
    await wait(10); // the microphone permission is asked and allowed here

    // Settings: keep running in the background.
    navKey.currentState?.push(MaterialPageRoute(builder: (_) => const SettingsScreen()));
    await wait(2.5);
    await tapText(tr('bg_switch'));
    await wait(8); // the notification permission, then the service starts
    navKey.currentState?.popUntil((r) => r.isFirst);
    await wait(2.5);

    // Talk on the channel, then open the mic for hands-free talk.
    intercom.talk.press();
    await wait(3);
    intercom.talk.release();
    await wait(1.5);
    await tapText(tr('open_mic'));
    await wait(3);

    debugPrint('FGS_HOME'); // the workflow leaves the app and shows the notification
    await wait(34);

    debugPrint('FGS_BACK');
    await wait(3);
    await tapText(tr('open_mic'));
    await wait(2);
    navKey.currentState?.push(MaterialPageRoute(builder: (_) => const SettingsScreen()));
    await wait(2.5);
    await tapText(tr('bg_switch'));
    await wait(4);
    debugPrint('FGS_END');
    await wait(3);
  });
}
