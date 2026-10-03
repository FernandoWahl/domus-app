import 'package:flutter_test/flutter_test.dart';
import 'package:domus_mobile/services/push_service.dart';

void main() {
  group('PushService.sanitizePath', () {
    test('aceita rotas internas, com query', () {
      expect(PushService.sanitizePath('/budgets/1'), '/budgets/1');
      expect(
        PushService.sanitizePath('/credit-cards/c/statement?invoice=i'),
        '/credit-cards/c/statement?invoice=i',
      );
      expect(PushService.sanitizePath('  /calendar '), '/calendar');
    });

    test('rejeita host, esquema, protocolo relativo e lixo', () {
      expect(PushService.sanitizePath('https://evil.com/x'), isNull);
      expect(PushService.sanitizePath('//evil.com/x'), isNull);
      expect(PushService.sanitizePath('javascript:alert(1)'), isNull);
      expect(PushService.sanitizePath('budgets/1'), isNull);
      expect(PushService.sanitizePath('/a\\b'), isNull);
      expect(PushService.sanitizePath('/a\nb'), isNull);
      expect(PushService.sanitizePath(''), isNull);
      expect(PushService.sanitizePath(null), isNull);
      expect(PushService.sanitizePath(42), isNull);
    });
  });
}
