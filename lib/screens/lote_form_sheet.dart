import 'package:flutter/material.dart';

import '../services/supabase_service.dart';
import '../theme/domus_theme.dart';

/// O que aconteceu ao fechar o sheet — espelha os eventos `saved`/
/// `saved-continue`/`deleted` de `LoteModal.vue`.
enum LoteFormAction { saved, savedContinue, deleted }

class LoteFormResult {
  const LoteFormResult(this.action, {this.quantity});
  final LoteFormAction action;
  final num? quantity;
}

/// Bottom sheet de criar/editar lote — equivalente nativo de
/// `src/components/inventory/LoteModal.vue`. `fromScanner` mostra o botão
/// extra "Salvar e escanear próximo" (mesmo texto/fluxo do Vue).
Future<LoteFormResult?> showLoteFormSheet(
  BuildContext context, {
  required String itemId,
  required String workspaceId,
  Map<String, dynamic>? loteToEdit,
  required String unitLabel,
  bool fromScanner = false,
}) {
  return showModalBottomSheet<LoteFormResult>(
    context: context,
    isScrollControlled: true,
    backgroundColor: DomusColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (ctx) => _LoteFormSheet(
      itemId: itemId,
      workspaceId: workspaceId,
      loteToEdit: loteToEdit,
      unitLabel: unitLabel,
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
    required this.fromScanner,
  });

  final String itemId;
  final String workspaceId;
  final Map<String, dynamic>? loteToEdit;
  final String unitLabel;
  final bool fromScanner;

  @override
  State<_LoteFormSheet> createState() => _LoteFormSheetState();
}

class _LoteFormSheetState extends State<_LoteFormSheet> {
  late final _quantityCtrl = TextEditingController(
    text: '${widget.loteToEdit?['quantity'] ?? 1}',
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
    super.dispose();
  }

  num get _quantity => num.tryParse(_quantityCtrl.text.replaceAll(',', '.')) ?? 0;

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

  String? _dateOnly(DateTime? d) =>
      d == null ? null : '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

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
        'expiration_date': _dateOnly(_expirationDate),
        'purchased_at': _dateOnly(_purchasedAt),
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
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isEdit ? 'Editar Lote' : 'Novo Lote',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: DomusColors.textPrimary,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _quantityCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: 'Quantidade (${widget.unitLabel})'),
              ),
              const SizedBox(height: 12),
              _DateField(
                label: 'Validade (opcional)',
                value: _expirationDate,
                onTap: () => _pickDate(expiration: true),
                onClear: _expirationDate == null ? null : () => setState(() => _expirationDate = null),
              ),
              const SizedBox(height: 12),
              _DateField(
                label: 'Comprado em',
                value: _purchasedAt,
                onTap: () => _pickDate(expiration: false),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: DomusColors.error, fontSize: 13)),
              ],
              const SizedBox(height: 20),
              if (isEdit)
                TextButton(
                  onPressed: _saving || _deleting ? null : _delete,
                  child: _deleting
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Excluir lote', style: TextStyle(color: DomusColors.error)),
                ),
              FilledButton(
                onPressed: _saving || _deleting ? null : () => _save(continueScanning: false),
                child: _saving
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Salvar'),
              ),
              if (widget.fromScanner) ...[
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: _saving || _deleting ? null : () => _save(continueScanning: true),
                  child: const Text('Salvar e escanear próximo'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DateField extends StatelessWidget {
  const _DateField({required this.label, required this.value, required this.onTap, this.onClear});

  final String label;
  final DateTime? value;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final text = value == null
        ? 'Sem data'
        : '${value!.day.toString().padLeft(2, '0')}/${value!.month.toString().padLeft(2, '0')}/${value!.year}';
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: onClear != null
              ? IconButton(icon: const Icon(Icons.close, size: 18), onPressed: onClear)
              : const Icon(Icons.calendar_today_rounded, size: 18),
        ),
        child: Text(text, style: const TextStyle(color: DomusColors.textPrimary)),
      ),
    );
  }
}
