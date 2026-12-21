import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// The user's settings and profile, kept in settings.json next to the
/// profile picture (avatar.jpg) in the app's own data folder. On Windows that
/// folder is %APPDATA%\QuantumIntercom, which installs and updates never touch.
class Prefs extends ChangeNotifier {
  Prefs._();
  static final instance = Prefs._();

  static const windowsFolder = 'QuantumIntercom';
  static const fileName = 'settings.json';
  static const avatarName = 'avatar.jpg';

  /// Set by tests and screenshots to keep their data somewhere else.
  static String? overrideDir;

  String _dir = '';
  Map<String, dynamic> _v = {};
  Uint8List? _avatar;

  String get dir => _dir;

  /// The data folder for these environment variables on Windows.
  static String windowsDir(Map<String, String> env) =>
      p.join(env['APPDATA'] ?? env['LOCALAPPDATA'] ?? env['USERPROFILE'] ?? Directory.current.path, windowsFolder);

  Future<void> load() async {
    if (overrideDir != null) {
      _dir = overrideDir!;
    } else if (!kIsWeb && Platform.isWindows) {
      _dir = windowsDir(Platform.environment);
    } else {
      _dir = (await getApplicationSupportDirectory()).path;
    }
    Directory(_dir).createSync(recursive: true);
    final f = File(p.join(_dir, fileName));
    _v = {};
    if (f.existsSync()) {
      try {
        final m = jsonDecode(f.readAsStringSync());
        if (m is Map<String, dynamic>) _v = m;
      } catch (_) {
        // A damaged file starts over with defaults rather than stopping the app.
      }
    }
    if ((_v['id'] as String? ?? '').isEmpty) {
      _v['id'] = newId();
      _write();
    }
    final a = File(p.join(_dir, avatarName));
    _avatar = a.existsSync() ? a.readAsBytesSync() : null;
    notifyListeners();
  }

  /// A random id for this device, such as `k3x9q2...`.
  static String newId() {
    final r = Random.secure();
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    return List.generate(16, (_) => chars[r.nextInt(chars.length)]).join();
  }

  void _write() {
    if (_dir.isEmpty) return;
    final f = File(p.join(_dir, fileName));
    final tmp = File('${f.path}.tmp');
    tmp.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(_v));
    tmp.renameSync(f.path);
  }

  T _get<T>(String k, T def) {
    final v = _v[k];
    return v is T ? v : def;
  }

  Future<void> set(String k, Object? v) async {
    if (v == null) {
      _v.remove(k);
    } else {
      _v[k] = v;
    }
    _write();
    notifyListeners();
  }

  /// Several settings in one write.
  Future<void> setAll(Map<String, Object?> values) async {
    for (final e in values.entries) {
      if (e.value == null) {
        _v.remove(e.key);
      } else {
        _v[e.key] = e.value;
      }
    }
    _write();
    notifyListeners();
  }

  String get id => _get('id', '');
  String get name => _get('name', '');
  bool get onboarded => _get('onboarded', false);
  String get lang => _get('lang', '');
  int get channel => _get('channel', 1);

  /// Keep the mic open on the channel instead of holding the button.
  bool get openMic => _get('open_mic', false);

  /// Answer audio calls at once, like an intercom on the wall.
  bool get autoAnswer => _get('auto_answer', false);
  bool get echoCancel => _get('aec', true);
  bool get noiseSuppress => _get('ns', true);
  bool get autoGain => _get('agc', true);
  bool get speaker => _get('speaker', true);

  /// Keep listening with the screen off (Android foreground service).
  bool get background => _get('background', false);

  /// Talk while holding a volume key (Android) or the space bar (Windows).
  bool get keysTalk => _get('keys_talk', true);

  /// A short beep when someone starts and stops talking.
  bool get beeps => _get('beeps', true);

  /// 'sd' (640x480), 'hd' (1280x720) or 'fhd' (1920x1080).
  String get video => _get('video', 'hd');

  /// Devices and ranges on other subnets to search, added by hand.
  List<String> get extraHosts {
    final v = _v['extra_hosts'];
    return v is List
        ? [
            for (final e in v)
              if (e is String) e
          ]
        : const [];
  }

  /// A Windows version the user chose to skip at the start-up check.
  String get skipUpdate => _get('skip_update', '');

  Uint8List? get avatar => _avatar;

  /// Changes whenever the picture changes, so other devices fetch it again.
  String get avatarTag => _get('avatar_tag', '');

  Future<void> setAvatar(Uint8List? jpg) async {
    final f = File(p.join(_dir, avatarName));
    if (jpg == null) {
      if (f.existsSync()) f.deleteSync();
      _avatar = null;
      await set('avatar_tag', null);
    } else {
      f.writeAsBytesSync(jpg);
      _avatar = jpg;
      await set('avatar_tag', DateTime.now().millisecondsSinceEpoch.toRadixString(36));
    }
  }

  /// For tests: forget everything held in memory.
  @visibleForTesting
  void reset() {
    _v = {};
    _avatar = null;
    _dir = '';
  }
}

final prefs = Prefs.instance;
