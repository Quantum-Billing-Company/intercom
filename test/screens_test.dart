import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quantum_intercom/demo.dart';
import 'package:quantum_intercom/engine/calls.dart';
import 'package:quantum_intercom/engine/intercom.dart';
import 'package:quantum_intercom/main.dart';
import 'package:quantum_intercom/prefs.dart';
import 'package:quantum_intercom/screens/home.dart';
import 'package:quantum_intercom/screens/settings.dart';

import 'helpers.dart';

void main() {
  late Directory dir;

  setUpAll(loadFonts);

  setUp(() async {
    startNetwork = false;
    dir = Directory.systemTemp.createTempSync('screens');
    Prefs.overrideDir = dir.path;
    prefs.reset();
    await prefs.load();
  });

  tearDown(() {
    intercom.calls.clearDemo();
    intercom.directory.clear();
    dir.deleteSync(recursive: true);
  });

  Future<void> phone(WidgetTester t, {Size size = const Size(412, 915)}) async {
    t.view.physicalSize = size * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
  }

  testWidgets('setup asks for a name before starting', (t) async {
    await phone(t);
    await t.pumpWidget(const IntercomApp());
    await t.pumpAndSettle();
    await snap(t, 'onboarding');
    expect(find.text('Welcome to Quantum Intercom'), findsOneWidget);
    await t.tap(find.text('Start'));
    await t.pump();
    expect(find.text('Enter your name'), findsOneWidget);
    expect(prefs.onboarded, isFalse);
    await t.enterText(find.byType(TextField), '  Huda  ');
    await t.tap(find.text('Start'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(prefs.onboarded, isTrue);
    expect(prefs.name, 'Huda');
    expect(find.text('Channel 1'), findsOneWidget);
  });

  for (final lang in ['en', 'ar']) {
    for (final (label, size) in [('phone', const Size(412, 915)), ('desktop', const Size(1366, 820))]) {
      testWidgets('home on a $label in $lang lists the team and who talks', (t) async {
        await phone(t, size: size);
        late Map<String, dynamic> people;
        await t.runAsync(() async => people = await Demo.load(lang));
        intercom.talk.demo(talking: [people['omar']!.id as String]);
        await t.pumpWidget(const IntercomApp());
        await t.pump(const Duration(milliseconds: 500));
        await snap(t, 'home_${label}_$lang');
        expect(t.takeException(), isNull);
        expect(find.text(lang == 'ar' ? 'عمر صالح يتحدث' : 'Omar Saleh is talking'), findsOneWidget);
        expect(find.text(lang == 'ar' ? 'رامي حداد' : 'Rami Haddad'), findsOneWidget);
        expect(find.byIcon(Icons.videocam_rounded), findsWidgets);
      });
    }
  }

  testWidgets('call screens: ringing, video and voice', (t) async {
    await phone(t);
    late Map<String, dynamic> people;
    await t.runAsync(() async => people = await Demo.load('en'));
    await t.pumpWidget(const IntercomApp());
    await t.pump(const Duration(milliseconds: 300));

    intercom.calls.demo(people['youssef'], CallState.incoming, withVideo: true, local: 'assets/demo/video_local.jpg');
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    await snap(t, 'call_incoming');
    expect(find.text('Incoming video call'), findsOneWidget);
    expect(find.text('Answer'), findsOneWidget);
    expect(find.text('Decline'), findsOneWidget);

    intercom.calls.demo(people['omar'], CallState.connected,
        withVideo: true, remote: 'assets/demo/video_remote.jpg', local: 'assets/demo/video_local.jpg');
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await snap(t, 'call_video');
    expect(find.text('Omar Saleh'), findsOneWidget);
    expect(find.text('Flip'), findsOneWidget);
    expect(find.textContaining('02:1'), findsOneWidget);

    intercom.calls.demo(people['khalid'], CallState.connected);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await snap(t, 'call_audio');
    expect(find.text('Flip'), findsNothing);
    expect(find.text('Mute'), findsOneWidget);
    expect(t.takeException(), isNull);

    intercom.calls.clearDemo();
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text('Channel 1'), findsOneWidget, reason: 'the call screen closes when the call is over');
  });

  testWidgets('settings show every section', (t) async {
    await phone(t);
    await t.runAsync(() => Demo.load('en'));
    await t.pumpWidget(MaterialApp(theme: IntercomApp.theme(Brightness.light), home: const SettingsScreen()));
    await t.pump();
    await snap(t, 'settings');
    for (final s in ['Profile', 'Sound', 'Echo cancellation', 'Noise suppression']) {
      expect(find.text(s), findsWidgets, reason: s);
    }
    await t.scrollUntilVisible(find.text('Answer voice calls automatically'), 300);
    await t.scrollUntilVisible(find.text('Running in the background'), 300);
    await t.scrollUntilVisible(find.text('Made by Quantum Billing'), 300);
    expect(t.takeException(), isNull);
  });
}
