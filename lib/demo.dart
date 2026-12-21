import 'package:flutter/services.dart';

import 'engine/intercom.dart';
import 'net/discovery.dart';
import 'prefs.dart';

/// A demo team for the store screenshots and the screen tests: no network,
/// just people on the list with pictures from assets/demo.
class Demo {
  Demo._();

  static Future<Uint8List> _pic(String key) async =>
      (await rootBundle.load('assets/demo/$key.jpg')).buffer.asUint8List();

  static String _s(String lang, String en, String ar) => lang == 'ar' ? ar : en;

  static Future<Map<String, Peer>> load(String lang) async {
    String s(String en, String ar) => _s(lang, en, ar);
    await prefs.setAll({
      'lang': lang,
      'name': s('Tariq Mansour', 'طارق منصور'),
      'onboarded': true,
      'channel': 1,
      'beeps': false,
      'keys_talk': true,
    });
    await prefs.setAvatar(await _pic('tariq'));
    intercom.addresses = ['192.168.1.23'];
    final d = intercom.directory..clear();
    final people = <String, Peer>{};
    var ip = 30;
    for (final (key, en, ar, ch, os, busy, photo) in [
      ('omar', 'Omar Saleh', 'عمر صالح', 1, 'android', false, true),
      ('youssef', 'Youssef Amin', 'يوسف أمين', 1, 'android', false, true),
      ('khalid', 'Khalid Al-Qahtani', 'خالد القحطاني', 1, 'windows', false, true),
      ('gate', 'Front gate', 'البوابة الرئيسية', 1, 'android', false, false),
      ('rami', 'Rami Haddad', 'رامي حداد', 3, 'android', false, true),
      ('faisal', 'Faisal Nasser', 'فيصل ناصر', 2, 'windows', true, true),
    ]) {
      final p = Peer(
        id: 'demo-$key',
        name: s(en, ar),
        address: '192.168.1.${ip++}',
        port: 47820,
        channel: ch,
        os: os,
        busy: busy,
      );
      if (photo) {
        p.avatarTag = key;
        p.markAvatar(await _pic(key));
      }
      people[key] = p;
      d.put(p);
    }
    intercom.talk.demo(connected: [for (final p in people.values) p.id]);
    return people;
  }
}
