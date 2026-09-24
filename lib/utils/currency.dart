import 'package:flutter/services.dart';

/// Formata número no padrão pt-BR sem símbolo: 1234.5 → "1.234,50".
/// Implementação manual pra não trazer o pacote `intl` só por isso.
String formatBrlNumber(num value, {int decimals = 2}) {
  final negative = value < 0;
  final fixed = value.abs().toStringAsFixed(decimals);
  final parts = fixed.split('.');
  final intPart = parts[0];
  final buffer = StringBuffer();
  for (var i = 0; i < intPart.length; i++) {
    if (i > 0 && (intPart.length - i) % 3 == 0) buffer.write('.');
    buffer.write(intPart[i]);
  }
  final decPart = parts.length > 1 ? ',${parts[1]}' : '';
  return '${negative ? '-' : ''}$buffer$decPart';
}

/// Moeda BRL: 1234.5 → "R$ 1.234,50". Aceita num/String/null (numeric do
/// Postgres pode chegar como String via PostgREST); inválido vira R$ 0,00.
String formatBrl(Object? value) => 'R\$ ${formatBrlNumber(toNum(value) ?? 0)}';

/// Converte valor vindo do Supabase (num ou String) pra num.
num? toNum(Object? value) {
  if (value == null) return null;
  if (value is num) return value;
  return num.tryParse(value.toString());
}

/// Texto digitado (máscara de centavos) → valor. "12,90" → 12.9; vazio/0 → null.
double? parseBrlInput(String text) {
  final digits = text.replaceAll(RegExp(r'\D'), '');
  if (digits.isEmpty) return null;
  final value = int.parse(digits) / 100;
  return value > 0 ? value : null;
}

/// Máscara de centavos igual ao `CurrencyInput.vue`: cada dígito empurra da
/// direita ("1" → "0,01", "129" → "1,29", "1290" → "12,90").
class CentsInputFormatter extends TextInputFormatter {
  const CentsInputFormatter();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty || int.parse(digits) == 0) {
      return const TextEditingValue(text: '');
    }
    // Limita a 12 dígitos (numeric(12,2) no banco).
    final trimmed = digits.length > 12 ? digits.substring(0, 12) : digits;
    final text = formatBrlNumber(int.parse(trimmed) / 100);
    return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
  }
}
