import 'package:flutter/material.dart';

import '../services/supabase_service.dart';
import '../theme/domus_theme.dart';
import '../utils/currency.dart';
import '../widgets/calculator_sheet.dart';

/// O que aconteceu ao fechar o sheet — espelha os eventos `saved`/
/// `saved-continue`/`deleted` de `LoteModal.vue`.
enum LoteFormAction { saved, savedContinue, deleted }

class LoteFormResult {
  const LoteFormResult(this.action, {this.quantity, this.expiration});
  final LoteFormAction action;
  final num? quantity;
  final String? expiration;
}

String _fmtDate(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String _fmtDateBr(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Bottom sheet de criar/editar lote — equivalente nativo de
/// `src/components/inventory/LoteModal.vue`. `fromScanner` mostra o botão
/// extra "Salvar e escanear próximo" (mesmo texto/fluxo do Vue). Visual
/// alinhado ao redesign "Scanner Mobile": cantos retos, stepper de
/// quantidade igual ao do formulário de item.
Future<LoteFormResult?> showLoteFormSheet(
  BuildContext context, {
  required String itemId,
  required String workspaceId,
  Map<String, dynamic>? loteToEdit,
  required String unitLabel,
  String? itemName,
  bool fromScanner = false,
}) {
  return showModalBottomSheet<LoteFormResult>(
    context: context,
    isScrollControlled: true,
    backgroundColor: DomusColors.surface,
    shape: const RoundedRectangleBorder(),
    builder: (ctx) => _LoteFormSheet(
      itemId: itemId,
      workspaceId: workspaceId,
      loteToEdit: loteToEdit,
      unitLabel: unitLabel,
      itemName: itemName,
      fromScanner: fromScanner,
    ),
  );
}

class _LoteFormSheet extends StatefulWidget {
  const _LoteFormSheet({
    required this.itemId,
    required this.workspaceId,
    required this.loteToEdit,
    required this.unitLabel,
    required this.itemName,
    required this.fromScanner,
  });

  final String itemId;
  final String workspaceId;
  final Map<String, dynamic>? loteToEdit;
  final String unitLabel;
  final String? itemName;
  final bool fromScanner;

  @override
  State<_LoteFormSheet> createState() => _LoteFormSheetState();
}

class _LoteFormSheetState extends State<_LoteFormSheet> {
  late final _quantityCtrl = TextEditingController(
    text: '${widget.loteToEdit?['quantity'] ?? 1}',
  );
  // Preço por unidade (opcional) — máscara de centavos igual ao CurrencyInput.vue.
  late final _priceCtrl = TextEditingController(
    text: (toNum(widget.loteToEdit?['unit_price']) ?? 0) > 0
        ? formatBrlNumber(toNum(widget.loteToEdit!['unit_price'])!)
        : '',
  );
  DateTime? _expirationDate;
  late DateTime _purchasedAt;
  bool _saving = false;
  bool _deleting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final edit = widget.loteToEdit;
    _expirationDate = edit?['expiration_date'] != null
        ? DateTime.tryParse(edit!['expiration_date'] as String)
        : null;
    _purchasedAt = edit?['purchased_at'] != null
        ? DateTime.tryParse(edit!['purchased_at'] as String) ?? DateTime.now()
        : DateTime.now();
  }

  @override
  void dispose() {
    _quantityCtrl.dispose();
    _priceCtrl.dispose();
    super.dispose();
  }

  num get _quantity => num.tryParse(_quantityCtrl.text.replaceAll(',', '.')) ?? 0;

  double? get _unitPrice => parseBrlInput(_priceCtrl.text);

  Future<void> _openCalculator() async {
    final value = await showCalculatorSheet(context, initialValue: _unitPrice ?? 0);
    if (value == null || !mounted) return;
    setState(() => _priceCtrl.text = value > 0 ? formatBrlNumber(value) : '');
  }

  void _bumpQuantity(num delta) {
    final next = (_quantity + delta).clamp(0, 999999);
    setState(() => _quantityCtrl.text = next == next.roundToDouble() ? next.toInt().toString() : next.toString());
  }

  Future<void> _pickDate({required bool expiration}) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: expiration ? (_expirationDate ?? DateTime.now()) : _purchasedAt,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    setState(() {
      if (expiration) {
        _expirationDate = picked;
      } else {
        _purchasedAt = picked;
      }
    });
  }

  Future<void> _save({required bool continueScanning}) async {
    if (_quantity <= 0) {
      setState(() => _error = 'Quantidade precisa ser maior que zero.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final payload = {
        'item_id': widget.itemId,
        'workspace_id': widget.workspaceId,
        'quantity': _quantity,
        'expiration_date': _expirationDate == null ? null : _fmtDate(_expirationDate!),
        'purchased_at': _fmtDate(_purchasedAt),
        // Vazio/0 vira null — preço é opcional.
        'unit_price': _unitPrice,
      };
      final loteId = widget.loteToEdit?['id'] as String?;
      if (loteId != null) {
        await SupabaseService.client.from('estoque_lotes').update(payload).eq('id', loteId);
      } else {
        await SupabaseService.client.from('estoque_lotes').insert(payload);
      }
      if (!mounted) return;
      Navigator.of(context).pop(LoteFormResult(
        continueScanning ? LoteFormAction.savedContinue : LoteFormAction.saved,
        quantity: _quantity,
        expiration: _expirationDate == null ? null : _fmtDateBr(_expirationDate!),
      ));
    } catch (e) {
      setState(() => _error = 'Não foi possível salvar o lote.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final loteId = widget.loteToEdit?['id'] as String?;
    if (loteId == null) return;
    setState(() => _deleting = true);
    try {
      await SupabaseService.client.from('estoque_lotes').delete().eq('id', loteId);
      if (!mounted) return;
      Navigator.of(context).pop(const LoteFormResult(LoteFormAction.deleted));
    } catch (e) {
      setState(() {
        _error = 'Não foi possível excluir o lote.';
        _deleting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.loteToEdit != null;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(child: Container(width: 40, height: 4, color: DomusColors.borderStrong)),
              const SizedBox(height: 16),
              Text(
                isEdit ? 'EDITAR LOTE' : 'NOVO LOTE',
                style: const TextStyle(fontSize: 10, letterSpacing: 1.2, color: DomusColors.textMuted),
              ),
              if (widget.itemName != null) ...[
                const SizedBox(height: 2),
                Text(widget.itemName!, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: Colors.white, letterSpacing: -.2)),
              ],
              const SizedBox(height: 22),
              const Text('QUANTIDADE', style: TextStyle(fontSize: 10, letterSpacing: 1.2, color: DomusColors.textSecondary)),
              const SizedBox(height: 8),
              Container(
                height: 64,
                decoration: BoxDecoration(border: Border.all(color: DomusColors.borderStrong)),
                child: Row(
                  children: [
                    _StepperButton(icon: Icons.remove_rounded, onTap: () => _bumpQuantity(-1)),
                    Expanded(
                      child: Container(
                        color: DomusColors.background,
                        alignment: Alignment.center,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(_quantityCtrl.text, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w600, color: Colors.white, letterSpacing: -.5)),
                            const SizedBox(width: 8),
                            Text(widget.unitLabel, style: const TextStyle(fontSize: 14, color: DomusColors.textMuted)),
                          ],
                        ),
                      ),
                    ),
                    _StepperButton(icon: Icons.add_rounded, onTap: () => _bumpQuantity(1), highlighted: true),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('VALIDADE', style: TextStyle(fontSize: 10, letterSpacing: 1.2, color: DomusColors.textSecondary)),
                        const SizedBox(height: 8),
                        InkWell(
                          onTap: () => _pickDate(expiration: true),
                          child: Container(
                            height: 52,
                            decoration: BoxDecoration(border: Border.all(color: DomusColors.borderStrong)),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: Row(
                              children: [
                                const Icon(Icons.calendar_today_rounded, color: DomusColors.amber, size: 16),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _expirationDate == null ? 'Sem data' : _fmtDateBr(_expirationDate!),
                                    style: TextStyle(fontSize: 15, color: _expirationDate == null ? DomusColors.textMuted : Colors.white),
                                  ),
                                ),
                                if (_expirationDate != null)
                                  InkWell(onTap: () => setState(() => _expirationDate = null), child: const Icon(Icons.close_rounded, size: 15, color: DomusColors.textMuted)),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('COMPRADO EM', style: TextStyle(fontSize: 10, letterSpacing: 1.2, color: DomusColors.textSecondary)),
                        const SizedBox(height: 8),
                        InkWell(
                          onTap: () => _pickDate(expiration: false),
                          child: Container(
                            height: 52,
                            decoration: BoxDecoration(border: Border.all(color: DomusColors.border)),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            alignment: Alignment.centerLeft,
                            child: Text(_fmtDateBr(_purchasedAt), style: const TextStyle(fontSize: 15, color: DomusColors.textSecondary)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),
              const Text('PREÇO POR UNIDADE · OPCIONAL', style: TextStyle(fontSize: 10, letterSpacing: 1.2, color: DomusColors.textSecondary)),
              const SizedBox(height: 8),
              Container(
                height: 52,
                decoration: BoxDecoration(border: Border.all(color: DomusColors.borderStrong)),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(border: Border(right: BorderSide(color: DomusColors.border))),
                      child: const Text('R\$', style: TextStyle(fontSize: 15, color: DomusColors.textMuted)),
                    ),
                    Expanded(
                      child: TextField(
                        controller: _priceCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: const [CentsInputFormatter()],
                        onChanged: (_) => setState(() {}),
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: Colors.white),
                        decoration: const InputDecoration(
                          hintText: '0,00',
                          hintStyle: TextStyle(color: DomusColors.textVeryMuted),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          filled: false,
                          contentPadding: EdgeInsets.symmetric(horizontal: 14),
                        ),
                      ),
                    ),
                    InkWell(
                      onTap: _openCalculator,
                      child: Container(
                        width: 52,
                        alignment: Alignment.center,
                        decoration: const BoxDecoration(border: Border(left: BorderSide(color: DomusColors.border))),
                        child: const Icon(Icons.calculate_outlined, color: DomusColors.amber, size: 20, semanticLabel: 'Abrir calculadora'),
                      ),
                    ),
                  ],
                ),
              ),
              if (_unitPrice != null && _quantity > 0) ...[
                const SizedBox(height: 6),
                Text('Total do lote: ${formatBrl(_unitPrice! * _quantity)}', style: const TextStyle(fontSize: 12, color: DomusColors.textMuted)),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: DomusColors.error, fontSize: 13)),
              ],
              const SizedBox(height: 24),
              if (isEdit)
                TextButton.icon(
                  onPressed: _saving || _deleting ? null : _delete,
                  icon: _deleting
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.delete_outline_rounded, size: 18, color: DomusColors.error),
                  label: const Text('Excluir lote', style: TextStyle(color: DomusColors.error)),
                ),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(shape: const RoundedRectangleBorder(), minimumSize: const Size.fromHeight(52)),
                  onPressed: _saving || _deleting ? null : () => _save(continueScanning: widget.fromScanner),
                  icon: _saving
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : Icon(widget.fromScanner ? Icons.qr_code_scanner_rounded : Icons.check_rounded, size: 18),
                  label: Text(widget.fromScanner ? 'Salvar e escanear próximo' : 'Salvar'),
                ),
              ),
              if (widget.fromScanner) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(shape: const RoundedRectangleBorder(), minimumSize: const Size.fromHeight(52)),
                    onPressed: _saving || _deleting ? null : () => _save(continueScanning: false),
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: const Text('Salvar e ficar aqui'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _StepperButton extends StatelessWidget {
  const _StepperButton({required this.icon, required this.onTap, this.highlighted = false});
  final IconData icon;
  final VoidCallback onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        width: 56,
        height: 64,
        color: highlighted ? DomusColors.amberSubtle : Colors.transparent,
        alignment: Alignment.center,
        child: Icon(icon, color: highlighted ? DomusColors.amber : DomusColors.textSecondary, size: 20),
      ),
    );
  }
}
