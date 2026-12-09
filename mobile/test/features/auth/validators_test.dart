// Form validation rules (contract limits of api/openapi.json 0.2.0).

import 'package:flutter_test/flutter_test.dart';
import 'package:food_recsys/features/auth/domain/validators.dart';

void main() {
  group('email', () {
    test('accepts ordinary addresses, also with surrounding spaces', () {
      expect(AuthValidators.email('ada@example.com'), isNull);
      expect(AuthValidators.email('  ada.l+tag@mail.example.org '), isNull);
    });

    test('rejects empty and malformed addresses', () {
      for (final bad in <String>[
        '',
        '   ',
        'ada',
        'ada@',
        '@example.com',
        'ada@example',
        'ada @example.com',
        'a@b@c.com',
      ]) {
        expect(AuthValidators.email(bad), isNotNull, reason: '"$bad"');
      }
    });
  });

  group('password', () {
    test('login only requires something (the server decides)', () {
      expect(AuthValidators.loginPassword(''), isNotNull);
      expect(AuthValidators.loginPassword('x'), isNull);
      expect(AuthValidators.loginPassword('x' * 128), isNull);
      expect(AuthValidators.loginPassword('x' * 129), isNotNull);
    });

    test('new password: 8..128 characters, boundaries included', () {
      expect(AuthValidators.newPassword(''), isNotNull);
      expect(AuthValidators.newPassword('x' * 7), isNotNull);
      expect(AuthValidators.newPassword('x' * 8), isNull);
      expect(AuthValidators.newPassword('x' * 128), isNull);
      expect(AuthValidators.newPassword('x' * 129), isNotNull);
    });

    test('spaces count: the password is not trimmed', () {
      expect(AuthValidators.newPassword('        '), isNull);
    });
  });

  group('display name', () {
    test('1..100 characters after trimming', () {
      expect(AuthValidators.displayName(''), isNotNull);
      expect(AuthValidators.displayName('   '), isNotNull);
      expect(AuthValidators.displayName('A'), isNull);
      expect(AuthValidators.displayName('x' * 100), isNull);
      expect(AuthValidators.displayName('x' * 101), isNotNull);
      expect(AuthValidators.displayName('  ${'x' * 100}  '), isNull);
    });
  });
}
