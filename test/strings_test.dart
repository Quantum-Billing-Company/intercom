import 'package:flutter_test/flutter_test.dart';
import 'package:quantum_intercom/strings.dart';

void main() {
  test('every text is in English and Arabic', () {
    for (final k in S.keys) {
      final row = S.row(k);
      expect(row.length, S.langs.length, reason: k);
      for (final v in row) {
        expect(v.trim(), isNotEmpty, reason: k);
      }
    }
  });

  test('both languages have the same placeholders', () {
    final ph = RegExp(r'\{\w+\}');
    for (final k in S.keys) {
      final row = S.row(k);
      final en = ph.allMatches(row[0]).map((m) => m[0]).toSet();
      for (final v in row.skip(1)) {
        expect(ph.allMatches(v).map((m) => m[0]).toSet(), en, reason: k);
      }
    }
  });

  test('a missing key shows the key, a missing language English', () {
    expect(S.t('en', 'no_such_key'), 'no_such_key');
    expect(S.t('fr', 'app'), 'Quantum Intercom');
    expect(S.t('ar', 'app'), 'كوانتم إنتركم');
  });

  test('every way a call can end has a message', () {
    for (final why in ['busy', 'declined', 'no_answer', 'unreachable', 'failed', 'missed', 'ended']) {
      expect(S.keys, contains('end_$why'));
    }
  });
}
