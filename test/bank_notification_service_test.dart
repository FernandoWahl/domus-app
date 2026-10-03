import 'dart:math';

import 'package:domus_mobile/services/bank_notification_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('token tem 43 caracteres base64url sem padding e varia', () {
    final a = BankNotificationService.generateToken();
    final b = BankNotificationService.generateToken();
    expect(a.length, 43);
    expect(RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(a), isTrue);
    expect(a, isNot(b));
  });

  test('token é determinístico com o mesmo gerador', () {
    expect(
      BankNotificationService.generateToken(Random(1)),
      BankNotificationService.generateToken(Random(1)),
    );
  });

  test('hash é sha256 em hex (vetor conhecido)', () {
    expect(
      BankNotificationService.hashToken('abc'),
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    );
  });
}
