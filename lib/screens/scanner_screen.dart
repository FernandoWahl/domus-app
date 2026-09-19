import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../services/supabase_service.dart';
import '../theme/domus_theme.dart';
import 'item_form_screen.dart';
import 'lote_form_sheet.dart';

const _unitLabels = {'un': 'Unidade', 'pacote': 'Pacote', 'garrafa': 'Garrafa', 'caixa': 'Caixa'};
String _unitLabel(String? code) => _unitLabels[code] ?? code ?? '';

enum _ScanState { scanning, lookingUp, permissionDenied, itemExisting }

/// Scanner de item nativo — equivalente a
/// `src/components/inventory/BarcodeScannerModal.vue`, mesma máquina de
/// estados (câmera → lookup no workspace → item existente ou formulário de
/// item novo), só que 100% Flutter (sem depender de câmera dentro da
/// WebView, que nunca funcionou de verdade — ver mobile/README.md).
class ScannerScreen extends StatefulWidget {
  const ScannerScreen({super.key, required this.workspaceId, required this.workspaceName});

  final String workspaceId;
  final String workspaceName;

  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen> {
  final _controller = MobileScannerController(
    formats: const [BarcodeFormat.ean13, BarcodeFormat.ean8, BarcodeFormat.upcA, BarcodeFormat.upcE, BarcodeFormat.code128],
  );
  final _manualCodeCtrl = TextEditingController();

  _ScanState _state = _ScanState.scanning;
  bool _handlingCode = false;
  bool _savedAnything = false;
  String? _permissionMessage;
  String? _pendingEan;
  String? _toast;

  Map<String, dynamic>? _foundItem;
  List<Map<String, dynamic>> _foundLotes = [];
  String? _foundItemPhotoUrl;

  final List<Map<String, dynamic>> _sessionItems = [];

  @override
  void dispose() {
    _controller.dispose();
    _manualCodeCtrl.dispose();
    super.dispose();
  }

  num get _foundBalance => _foundLotes.fold<num>(0, (sum, l) => sum + (l['quantity'] as num? ?? 0));

  Future<void> _handleCode(String ean) async {
    if (_handlingCode) return;
    _handlingCode = true;
    await _controller.stop();
    setState(() {
      _state = _ScanState.lookingUp;
      _pendingEan = ean;
    });
    try {
      final existing = await SupabaseService.client
          .from('estoque_items')
          .select('*, categories(name), estoque_brands(name), estoque_locations(name)')
          .eq('workspace_id', widget.workspaceId)
          .eq('ean', ean)
          .maybeSingle();

      if (existing != null) {
        await _loadFoundItem(existing);
        setState(() => _state = _ScanState.itemExisting);
        _handlingCode = false;
        return;
      }

      _handlingCode = false;
      if (!mounted) return;
      final result = await Navigator.of(context).push<ItemFormResult>(
        MaterialPageRoute(
          builder: (_) => ItemFormScreen(
            workspaceId: widget.workspaceId,
            workspaceName: widget.workspaceName,
            initialEan: ean,
          ),
        ),
      );
      if (!mounted) return;
      if (result == null) {
        _resumeScanning();
        return;
      }
      _savedAnything = true;
      if (result.outcome == ItemFormOutcome.savedContinue) {
        setState(() {
          _sessionItems.add({'name': result.name, 'quantity': result.quantity, 'unit': result.unit});
          _toast = 'Item salvo — ${result.name}, ${result.quantity} ${_unitLabel(result.unit)}';
        });
        _resumeScanning();
      } else {
        Navigator.of(context).pop(true);
      }
    } catch (_) {
      _handlingCode = false;
      _resumeScanning();
    }
  }

  Future<void> _loadFoundItem(Map<String, dynamic> item) async {
    final lotes = await SupabaseService.client
        .from('estoque_lotes')
        .select('*')
        .eq('item_id', item['id'] as String)
        .order('expiration_date', ascending: true, nullsFirst: false);

    String? photoUrl;
    final imagePath = item['image_path'] as String?;
    if (imagePath != null) {
      try {
        photoUrl = await SupabaseService.client.storage.from('estoque-items').createSignedUrl(imagePath, 300);
      } catch (_) {}
    }

    if (!mounted) return;
    setState(() {
      _foundItem = item;
      _foundLotes = List<Map<String, dynamic>>.from(lotes);
      _foundItemPhotoUrl = photoUrl;
    });
  }

  void _resumeScanning() {
    setState(() {
      _foundItem = null;
      _foundLotes = [];
      _foundItemPhotoUrl = null;
      _pendingEan = null;
      _state = _ScanState.scanning;
    });
    _controller.start().catchError((_) {
      setState(() {
        _permissionMessage = 'Pra ler o código de barras o app precisa da câmera. Você pode liberar agora ou digitar o código na mão.';
        _state = _ScanState.permissionDenied;
      });
    });
  }

  void _submitManualCode() {
    final code = _manualCodeCtrl.text.trim();
    if (code.isEmpty) return;
    _manualCodeCtrl.clear();
    _handleCode(code);
  }

  Future<void> _openNewLote() async {
    final result = await showLoteFormSheet(
      context,
      itemId: _foundItem!['id'] as String,
      workspaceId: widget.workspaceId,
      unitLabel: _unitLabel(_foundItem!['unit'] as String?),
      fromScanner: true,
    );
    await _onLoteResult(result);
  }

  Future<void> _editLote(Map<String, dynamic> lote) async {
    final result = await showLoteFormSheet(
      context,
      itemId: _foundItem!['id'] as String,
      workspaceId: widget.workspaceId,
      loteToEdit: lote,
      unitLabel: _unitLabel(_foundItem!['unit'] as String?),
      fromScanner: true,
    );
    await _onLoteResult(result);
  }

  Future<void> _onLoteResult(LoteFormResult? result) async {
    if (result == null) return;
    _savedAnything = true;
    if (result.action == LoteFormAction.savedContinue) {
      setState(() {
        _sessionItems.add({
          'name': _foundItem?['name'] ?? '',
          'quantity': result.quantity ?? 0,
          'unit': _foundItem?['unit'] ?? 'un',
        });
        _toast = 'Lote salvo — ${_foundItem?['name']}, ${result.quantity} ${_unitLabel(_foundItem?['unit'] as String?)}';
      });
      _resumeScanning();
    } else {
      if (_foundItem != null) await _loadFoundItem(_foundItem!);
      if (result.action == LoteFormAction.saved) {
        setState(() => _toast = 'Lote salvo.');
      }
    }
  }

  void _close() {
    Navigator.of(context).pop(_savedAnything);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_savedAnything);
      },
      child: Scaffold(
        backgroundColor: DomusColors.background,
        body: SafeArea(
          child: switch (_state) {
            _ScanState.itemExisting => _buildItemExisting(),
            _ => _buildScanningPanel(),
          },
        ),
      ),
    );
  }

  Widget _buildScanningPanel() {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              const Text('ESCANEAR', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold, letterSpacing: 1)),
              const Spacer(),
              IconButton(
                onPressed: _close,
                icon: const Icon(Icons.close, color: Colors.white),
                style: IconButton.styleFrom(side: const BorderSide(color: Colors.white24)),
              ),
            ],
          ),
        ),
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (_state != _ScanState.permissionDenied)
                Container(
                  color: const Color(0xFF201E1D),
                  child: MobileScanner(
                    controller: _controller,
                    onDetect: (capture) {
                      final code = capture.barcodes.firstOrNull?.rawValue;
                      if (code != null && _state == _ScanState.scanning) _handleCode(code);
                    },
                    errorBuilder: (ctx, error, child) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (!mounted) return;
                        setState(() {
                          _permissionMessage = error.errorCode == MobileScannerErrorCode.permissionDenied
                              ? null
                              : 'Nenhuma câmera encontrada nesse aparelho.';
                          _state = _ScanState.permissionDenied;
                        });
                      });
                      return const ColoredBox(color: Color(0xFF201E1D));
                    },
                  ),
                )
              else
                _buildPermissionDenied(),
              if (_state != _ScanState.permissionDenied)
                Center(
                  child: Container(
                    width: 290,
                    height: 170,
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: _state == _ScanState.lookingUp ? const Color(0xFFEF4444) : Colors.transparent,
                        width: 2,
                      ),
                    ),
                    child: _state == _ScanState.lookingUp
                        ? const Icon(Icons.qr_code_scanner_rounded, size: 56, color: Color(0xFFF87171))
                        : CustomPaint(painter: _CornersPainter()),
                  ),
                ),
              if (_toast != null && _state == _ScanState.scanning)
                Positioned(
                  top: 12,
                  left: 16,
                  right: 16,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(color: const Color(0xFF10B981), borderRadius: BorderRadius.circular(12)),
                    child: Row(
                      children: [
                        const Icon(Icons.check_circle, color: Colors.white, size: 18),
                        const SizedBox(width: 8),
                        Expanded(child: Text(_toast!, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w500))),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        Container(
          decoration: const BoxDecoration(
            color: DomusColors.surface,
            border: Border(top: BorderSide(color: DomusColors.border)),
          ),
          padding: const EdgeInsets.all(16),
          child: _buildBottomPanel(),
        ),
      ],
    );
  }

  Widget _buildPermissionDenied() {
    return Container(
      color: const Color(0xFF201E1D),
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.videocam_off_rounded, size: 56, color: DomusColors.error),
            const SizedBox(height: 16),
            const Text('Sem acesso à câmera', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text(
              _permissionMessage ?? 'Pra ler o código de barras o app precisa da câmera. Você pode liberar agora ou digitar o código na mão.',
              style: const TextStyle(color: Colors.white60, fontSize: 14),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _resumeScanning, child: const Text('Permitir acesso à câmera')),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _manualCodeCtrl,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(hintText: 'Ou digite o código'),
                    onSubmitted: (_) => _submitManualCode(),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(onPressed: _submitManualCode, child: const Text('Buscar')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomPanel() {
    if (_state == _ScanState.lookingUp) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: const LinearProgressIndicator(minHeight: 6, color: Color(0xFFEF4444)),
          ),
          const SizedBox(height: 8),
          const Text('CÓDIGO CAPTURADO', style: TextStyle(fontSize: 11, color: DomusColors.textMuted, letterSpacing: 1)),
          const SizedBox(height: 4),
          const Text('Buscando produto…', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: DomusColors.textPrimary)),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('EAN $_pendingEan', style: const TextStyle(color: DomusColors.textSecondary)),
              const Text('Open Food Facts', style: TextStyle(color: DomusColors.textMuted)),
            ],
          ),
        ],
      );
    }
    if (_state == _ScanState.permissionDenied) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('AGUARDANDO CÓDIGO', style: TextStyle(fontSize: 11, color: DomusColors.textMuted, letterSpacing: 1)),
        const SizedBox(height: 4),
        const Text('Aponte a câmera pro código de barras', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: DomusColors.textPrimary)),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _manualCodeCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(hintText: 'Ou digite o código'),
                onSubmitted: (_) => _submitManualCode(),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(onPressed: _submitManualCode, child: const Text('Buscar')),
            const SizedBox(width: 8),
            IconButton(
              onPressed: () => _controller.toggleTorch(),
              icon: const Icon(Icons.bolt, color: DomusColors.textSecondary),
              style: IconButton.styleFrom(side: const BorderSide(color: DomusColors.border)),
            ),
          ],
        ),
        if (_sessionItems.isNotEmpty) ...[
          const SizedBox(height: 12),
          const Divider(color: DomusColors.border),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('NESTA SESSÃO', style: TextStyle(fontSize: 11, color: DomusColors.textMuted, letterSpacing: 1)),
              Text('${_sessionItems.length} ${_sessionItems.length == 1 ? 'item' : 'itens'}', style: const TextStyle(fontSize: 11, color: DomusColors.textMuted)),
            ],
          ),
          const SizedBox(height: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 96),
            child: ListView(
              shrinkWrap: true,
              children: _sessionItems
                  .map((e) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Text.rich(
                          TextSpan(
                            text: '${e['name']} ',
                            style: const TextStyle(color: DomusColors.textPrimary, fontSize: 13),
                            children: [
                              TextSpan(
                                text: '+${e['quantity']} ${_unitLabel(e['unit'] as String?)}',
                                style: const TextStyle(color: DomusColors.success, fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ),
                      ))
                  .toList(),
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: _close, child: const Text('Concluir e voltar pra Itens')),
        ],
      ],
    );
  }

  Widget _buildItemExisting() {
    final item = _foundItem!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: DomusColors.border))),
          child: Row(
            children: [
              const Text('JÁ NO SEU ESTOQUE', style: TextStyle(color: DomusColors.textSecondary, fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 1)),
              const Spacer(),
              IconButton(
                onPressed: _close,
                icon: const Icon(Icons.close, color: DomusColors.textSecondary),
                style: IconButton.styleFrom(side: const BorderSide(color: DomusColors.border)),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      color: DomusColors.surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: DomusColors.border),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: _foundItemPhotoUrl != null
                        ? Image.network(_foundItemPhotoUrl!, fit: BoxFit.contain)
                        : const Icon(Icons.inventory_2_outlined, color: DomusColors.textMuted),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item['name'] as String? ?? '', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: DomusColors.textPrimary)),
                        Text(
                          [
                            (item['estoque_brands'] as Map?)?['name'],
                            (item['estoque_locations'] as Map?)?['name'],
                          ].whereType<String>().join(' · '),
                          style: const TextStyle(color: DomusColors.textSecondary, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                decoration: BoxDecoration(border: Border.all(color: DomusColors.border), borderRadius: BorderRadius.circular(12)),
                child: Row(
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('SALDO ATUAL', style: TextStyle(fontSize: 10, color: DomusColors.textMuted, letterSpacing: 1)),
                            Text('$_foundBalance ${_unitLabel(item['unit'] as String?)}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: DomusColors.textPrimary)),
                          ],
                        ),
                      ),
                    ),
                    Container(width: 1, height: 48, color: DomusColors.border),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('MÍN. / LOTES', style: TextStyle(fontSize: 10, color: DomusColors.textMuted, letterSpacing: 1)),
                            Text('mín. ${item['min_quantity'] ?? 0} · ${_foundLotes.length} lotes', style: const TextStyle(fontSize: 13, color: DomusColors.textSecondary)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const Text('LOTES — TOQUE PRA EDITAR', style: TextStyle(fontSize: 11, color: DomusColors.textMuted, letterSpacing: 1)),
              const SizedBox(height: 8),
              if (_foundLotes.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text('Nenhum lote aberto. Crie um lote novo pra dar entrada.', style: TextStyle(color: DomusColors.textMuted)),
                )
              else
                ..._foundLotes.map((lote) => Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: DomusColors.surface, borderRadius: BorderRadius.circular(10)),
                      child: InkWell(
                        onTap: () => _editLote(lote),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('${lote['quantity']} ${_unitLabel(item['unit'] as String?)}', style: const TextStyle(color: DomusColors.textPrimary, fontWeight: FontWeight.w600)),
                                  if (lote['expiration_date'] != null)
                                    Text('Vence ${lote['expiration_date']}', style: const TextStyle(color: DomusColors.textMuted, fontSize: 12)),
                                ],
                              ),
                            ),
                            const Icon(Icons.edit_outlined, size: 16, color: DomusColors.textMuted),
                          ],
                        ),
                      ),
                    )),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: const BoxDecoration(border: Border(top: BorderSide(color: DomusColors.border))),
          child: Column(
            children: [
              FilledButton.icon(
                onPressed: _openNewLote,
                icon: const Icon(Icons.add),
                label: const Text('Criar lote novo'),
              ),
              TextButton(onPressed: _resumeScanning, child: const Text('Escanear outro')),
            ],
          ),
        ),
      ],
    );
  }
}

class _CornersPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFFEF4444)
      ..strokeWidth = 4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    const len = 28.0;
    canvas.drawLine(const Offset(0, 0), const Offset(len, 0), paint);
    canvas.drawLine(const Offset(0, 0), const Offset(0, len), paint);
    canvas.drawLine(Offset(size.width, 0), Offset(size.width - len, 0), paint);
    canvas.drawLine(Offset(size.width, 0), Offset(size.width, len), paint);
    canvas.drawLine(Offset(0, size.height), Offset(len, size.height), paint);
    canvas.drawLine(Offset(0, size.height), Offset(0, size.height - len), paint);
    canvas.drawLine(Offset(size.width, size.height), Offset(size.width - len, size.height), paint);
    canvas.drawLine(Offset(size.width, size.height), Offset(size.width, size.height - len), paint);
    final linePaint = Paint()
      ..color = const Color(0x99EF4444)
      ..strokeWidth = 1.5;
    canvas.drawLine(Offset(0, size.height / 2), Offset(size.width, size.height / 2), linePaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

extension _FirstOrNull<T> on List<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
