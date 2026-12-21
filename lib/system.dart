import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The few things the app needs from Android itself (see MainActivity.kt and
/// IntercomService.kt): the background service, the Wi-Fi multicast lock
/// that lets broadcasts in, the ringtone, short beeps and the volume keys.
/// On Windows the beeps and ring use the system sounds; the rest is not needed.
class System {
  System._();

  static const _ch = MethodChannel('quantum_intercom/system');
  static bool get _android => !kIsWeb && Platform.isAndroid;
  static bool get _windows => !kIsWeb && Platform.isWindows;

  /// Called with true when a talk key goes down and false when it comes up.
  static void Function(bool down)? onTalkKey;

  /// Called when Android says the networks changed (Wi-Fi joined or left),
  /// with a key for the network the app is bound to now.
  static void Function(String network)? onNetworkChanged;
  static Timer? _ring;

  static void init() {
    if (!_android) return;
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'talkKey') onTalkKey?.call(call.arguments == true);
      if (call.method == 'networkChanged') {
        onNetworkChanged?.call(call.arguments is String ? call.arguments as String : '');
      }
      return null;
    });
  }

  static Future<T?> _call<T>(String method, [Object? args]) async {
    if (!_android) return null;
    try {
      return await _ch.invokeMethod<T>(method, args);
    } catch (e) {
      debugPrint('system.$method: $e');
      return null;
    }
  }

  /// Lets Wi-Fi broadcasts reach the app (Android filters them otherwise).
  static Future<void> multicastLock(bool on) => _call('multicastLock', on);

  /// This phone's addresses with their real network sizes, or null off
  /// Android (Dart's own list is used there).
  static Future<List<Map<dynamic, dynamic>>?> interfaces() async {
    final l = await _call<List<dynamic>>('interfaces');
    return l?.whereType<Map<dynamic, dynamic>>().toList();
  }

  /// Keeps the app's traffic on the Wi-Fi even when it has no internet
  /// (Android would send it over mobile data, away from the other devices).
  static Future<void> useLan(bool on) => _call('useLan', on);

  /// Windows: asks (with the Windows admin prompt) to let other devices on
  /// the network reach this app through Windows Firewall. Returns false when
  /// the prompt could not be shown.
  static Future<bool> allowFirewall() async {
    if (!_windows) return false;
    try {
      final exe = Platform.resolvedExecutable;
      final dir = await Directory.systemTemp.createTemp('quantum-intercom-');
      final cmd = File('${dir.path}\\allow.cmd');
      await cmd.writeAsString([
        '@echo off',
        'netsh advfirewall firewall delete rule name="Quantum Intercom" >nul 2>&1',
        'netsh advfirewall firewall add rule name="Quantum Intercom" dir=in action=allow program="$exe" enable=yes profile=any',
        '',
      ].join('\r\n'));
      final r = await Process.run('powershell.exe', [
        '-NoProfile',
        '-WindowStyle',
        'Hidden',
        '-Command',
        "Start-Process -FilePath '${cmd.path}' -Verb RunAs -WindowStyle Hidden -Wait",
      ]);
      return r.exitCode == 0;
    } catch (e) {
      debugPrint('firewall: $e');
      return false;
    }
  }

  /// Starts or stops the background service with its notification.
  static Future<void> background(bool on, {String title = '', String text = ''}) =>
      on ? _call('startService', {'title': title, 'text': text}) : _call('stopService');

  /// Opens the battery settings where the app can be let run unrestricted.
  static Future<void> batterySettings() => _call('batterySettings');

  /// True when Android may stop the app to save battery.
  static Future<bool> batteryRestricted() async => (await _call<bool>('batteryRestricted')) ?? false;

  /// Rings for an incoming call: the ringtone, plus a notification that opens
  /// the app when it is in the background.
  static Future<void> ring(String caller, {String text = ''}) async {
    if (_windows) {
      _ring?.cancel();
      SystemSound.play(SystemSoundType.alert);
      _ring = Timer.periodic(const Duration(seconds: 2), (_) => SystemSound.play(SystemSoundType.alert));
      return;
    }
    await _call('ring', {'caller': caller, 'text': text});
  }

  static Future<void> stopRing() async {
    _ring?.cancel();
    _ring = null;
    await _call('stopRing');
  }

  /// A short beep when someone starts (high) or stops (low) talking.
  static Future<void> beep({bool start = true}) async {
    if (_windows) {
      SystemSound.play(SystemSoundType.click);
      return;
    }
    await _call('beep', start);
  }

  /// Asks Android for 'mic', 'camera' and 'notifications' where not given
  /// yet. True when all of them are allowed (always true off Android).
  static Future<bool> permissions(List<String> which) async {
    if (!_android) return true;
    return (await _call<bool>('permissions', which)) ?? false;
  }

  /// Sends the app to the background instead of closing it (Back with the
  /// background setting on).
  static Future<void> moveToBack() => _call('moveToBack');

  /// Whether the volume keys talk on the channel (only while the app is open).
  static Future<void> talkKeys(bool on) => _call('talkKeys', on);
}
