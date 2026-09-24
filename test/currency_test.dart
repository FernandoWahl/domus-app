import 'package:flutter_test/flutter_test.dart';
import 'package:domus_mobile/utils/currency.dart';
import 'package:domus_mobile/widgets/calculator_sheet.dart';

TextEditingValue _type(String text) =>
    const CentsInputFormatter().formatEditUpdate(TextEditingValue.empty, TextEditingValue(text: text));

void main() {
  group('formatBrl', () {
    test('formata milhar e centavos', () {
      expect(formatBrl(1234.5), 'R\$ 1.234,50');
      expect(formatBrl(0.1), 'R\$ 0,10');
      expect(formatBrl(1000000), 'R\$ 1.000.000,00');
    });
    test('aceita string do PostgREST e nulo', () {
      expect(formatBrl('12.90'), 'R\$ 12,90');
      expect(formatBrl(null), 'R\$ 0,00');
      expect(formatBrl('abc'), 'R\$ 0,00');
    });
  });

  group('CentsInputFormatter / parseBrlInput', () {
    test('digitos empurram da direita', () {
      expect(_type('1').text, '0,01');
      expect(_type('129').text, '1,29');
      expect(_type('1290').text, '12,90');
      expect(_type('123456').text, '1.234,56');
    });
    test('vazio ou zero limpa o campo', () {
      expect(_type('').text, '');
      expect(_type('000').text, '');
    });
    test('parse devolve null pra vazio/zero', () {
      expect(parseBrlInput('12,90'), 12.9);
      expect(parseBrlInput('1.234,56'), 1234.56);
      expect(parseBrlInput(''), isNull);
      expect(parseBrlInput('0,00'), isNull);
    });
  });

  group('CalculatorEngine', () {
    test('12,90 x 6 = 77,4', () {
      final c = CalculatorEngine();
      for (final d in ['1', '2']) {
        c.inputDigit(d);
      }
      c.inputDecimal();
      for (final d in ['9', '0']) {
        c.inputDigit(d);
      }
      c.inputOperator('*');
      c.inputDigit('6');
      expect(c.confirm(), 77.4);
    });
    test('divisão de pacote: 25 / 4 = 6,25', () {
      final c = CalculatorEngine(25);
      c.inputOperator('/');
      c.inputDigit('4');
      c.calculate();
      expect(c.display, '6,25');
    });
    test('divisão por zero mantém valor anterior', () {
      final c = CalculatorEngine(10);
      c.inputOperator('/');
      c.inputDigit('0');
      expect(c.confirm(), 10);
    });
    test('valor inicial com centavos', () {
      expect(CalculatorEngine(12.9).display, '12,90');
      expect(CalculatorEngine(0).display, '0');
    });
  });
}
