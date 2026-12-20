import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:quantum_intercom/prefs.dart';

void main() {
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('prefs');
    Prefs.overrideDir = dir.path;
    prefs.reset();
  });

  tearDown(() => dir.deleteSync(recursive: true));

  test('a first start makes an id and the defaults', () async {
    await prefs.load();
    expect(prefs.id.length, 16);
    expect(prefs.onboarded, isFalse);
    expect(prefs.channel, 1);
    expect(prefs.echoCancel, isTrue);
    expect(prefs.noiseSuppress, isTrue);
    expect(prefs.autoGain, isTrue);
    expect(prefs.background, isFalse);
    expect(prefs.autoAnswer, isFalse);
    expect(File('${dir.path}/${Prefs.fileName}').existsSync(), isTrue);
  });

  test('settings are kept across starts', () async {
    await prefs.load();
    final id = prefs.id;
    await prefs.setAll({'name': 'Huda', 'channel': 7, 'onboarded': true, 'aec': false});
    prefs.reset();
    await prefs.load();
    expect(prefs.id, id);
    expect(prefs.name, 'Huda');
    expect(prefs.channel, 7);
    expect(prefs.onboarded, isTrue);
    expect(prefs.echoCancel, isFalse);
    await prefs.set('name', null);
    expect(prefs.name, '');
  });

  test('a damaged file starts over instead of failing', () async {
    File('${dir.path}/${Prefs.fileName}').writeAsStringSync('{not json');
    await prefs.load();
    expect(prefs.id, isNotEmpty);
  });

  test('the picture is saved, tagged and removed', () async {
    await prefs.load();
    expect(prefs.avatar, isNull);
    expect(prefs.avatarTag, '');
    await prefs.setAvatar(Uint8List.fromList([9, 8, 7]));
    expect(prefs.avatarTag, isNotEmpty);
    prefs.reset();
    await prefs.load();
    expect(prefs.avatar, [9, 8, 7]);
    await prefs.setAvatar(null);
    expect(prefs.avatar, isNull);
    expect(prefs.avatarTag, '');
    expect(File('${dir.path}/${Prefs.avatarName}').existsSync(), isFalse);
  });

  test('Windows keeps its data in %APPDATA%', () {
    expect(Prefs.windowsDir({'APPDATA': r'C:\Users\a\AppData\Roaming'}), endsWith(Prefs.windowsFolder));
    expect(Prefs.windowsDir({'APPDATA': '/x'}), contains('/x'));
  });
}
