import 'package:flutter/material.dart';

import '../theme/domus_theme.dart';
import '../utils/currency.dart';

/// Lógica da calculadora — porte de `src/components/common/Calculator.vue`
/// (mesmo fluxo de operador pendente). Separada do widget pra ser testável.
class CalculatorEngine {
  CalculatorEngine([num initial = 0]) {
    _display = initial == 0 ? '0' : formatBrlNumber(initial).replaceAll(RegExp(r',00$'), '');
  }

  String _display = '0';
  double _previous = 0;
  String _operator = '';
  bool _waitingForOperand = false;

  String get display => _display;
  String get pendingOperator => _operator;
  double get value => _parse(_display);

  static double _parse(String v) => double.tryParse(v.replaceAll('.', '').replaceAll(',', '.')) ?? 0;

  static String _format(double v) {
    final rounded = (v * 100).round() / 100;
    final text = formatBrlNumber(rounded);
    return text.endsWith(',00') ? text.substring(0, text.length - 3) : text;
  }

  void inputDigit(String digit) {
    if (_waitingForOperand) {
      _display = digit;
      _waitingForOperand = false;
    } else {
      _display = _display == '0' ? digit : _display + digit;
    }
  }

  void inputDecimal() {
    if (_waitingForOperand) {
      _display = '0,';
      _waitingForOperand = false;
    } else if (!_display.contains(',')) {
      _display += ',';
    }
  }

  void inputOperator(String next) {
    if (_operator.isNotEmpty && !_waitingForOperand) {
      final result = _perform();
      _display = _format(result);
      _previous = result;
    } else {
      _previous = value;
    }
    _waitingForOperand = true;
    _operator = next;
  }

  double _perform() {
    final current = value;
    switch (_operator) {
      case '+':
        return _previous + current;
      case '-':
        return _previous - current;
      case '*':
        return _previous * current;
      case '/':
        return current != 0 ? _previous / current : _previous;
      default:
        return current;
    }
  }

  void calculate() {
    if (_operator.isEmpty || _waitingForOperand) return;
    _display = _format(_perform());
    _previous = 0;
    _operator = '';
    _waitingForOperand = true;
  }

  void clear() {
    _display = '0';
    _previous = 0;
    _operator = '';
    _waitingForOperand = false;
  }

  /// Valor final — resolve operação pendente antes (ex.: "12 × 3" e confirmar).
  double confirm() {
    calculate();
    return (value * 100).round() / 100;
  }
}

/// Abre a calculadora como bottom sheet. Retorna o valor confirmado ou null.
Future<double?> showCalculatorSheet(BuildContext context, {num initialValue = 0}) {
  return showModalBottomSheet<double>(
    context: context,
    backgroundColor: DomusColors.surface,
    shape: const RoundedRectangleBorder(),
    builder: (_) => _CalculatorSheet(initialValue: initialValue),
  );
}

class _CalculatorSheet extends StatefulWidget {
  const _CalculatorSheet({required this.initialValue});
  final num initialValue;

  @override
  State<_CalculatorSheet> createState() => _CalculatorSheetState();
}

class _CalculatorSheetState extends State<_CalculatorSheet> {
  late final CalculatorEngine _engine = CalculatorEngine(widget.initialValue);

  static const _opSymbols = {'+': '+', '-': '−', '*': '×', '/': '÷'};

  void _tap(void Function() action) => setState(action);

  Widget _key(String label, VoidCallback onTap, {bool accent = false, bool muted = false}) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Material(
          color: accent ? DomusColors.amber : (muted ? DomusColors.surfaceElevated : DomusColors.background),
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              height: 56,
              child: Center(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w500,
                    color: accent ? Colors.black : (muted ? DomusColors.amber : Colors.white),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final op = _engine.pendingOperator;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(15, 10, 15, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(child: Container(width: 40, height: 4, color: DomusColors.borderStrong)),
            const SizedBox(height: 14),
            const Text('CALCULADORA', style: TextStyle(fontSize: 10, letterSpacing: 1.2, color: DomusColors.textMuted)),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(color: DomusColors.background, border: Border.all(color: DomusColors.border)),
              child: Row(
                children: [
                  Text(op.isEmpty ? '' : _opSymbols[op]!, style: const TextStyle(fontSize: 18, color: DomusColors.amber)),
                  const Spacer(),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(_engine.display, style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w600, color: Colors.white)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Row(children: [
              _key('C', () => _tap(_engine.clear), muted: true),
              _key('÷', () => _tap(() => _engine.inputOperator('/')), muted: true),
              _key('×', () => _tap(() => _engine.inputOperator('*')), muted: true),
              _key('−', () => _tap(() => _engine.inputOperator('-')), muted: true),
            ]),
            for (final row in const [['7', '8', '9'], ['4', '5', '6'], ['1', '2', '3']])
              Row(children: [
                for (final d in row) _key(d, () => _tap(() => _engine.inputDigit(d))),
                if (row.first == '7') _key('+', () => _tap(() => _engine.inputOperator('+')), muted: true),
                if (row.first == '4') _key('=', () => _tap(_engine.calculate), muted: true),
                if (row.first == '1') const Expanded(child: SizedBox()),
              ]),
            Row(children: [
              _key('0', () => _tap(() => _engine.inputDigit('0'))),
              _key(',', () => _tap(_engine.inputDecimal)),
              Expanded(
                flex: 2,
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: FilledButton(
                    style: FilledButton.styleFrom(shape: const RoundedRectangleBorder(), minimumSize: const Size.fromHeight(56)),
                    onPressed: () => Navigator.of(context).pop(_engine.confirm()),
                    child: const Text('Usar valor', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  ),
                ),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
