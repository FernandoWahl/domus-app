import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../services/supabase_service.dart';
import '../theme/domus_theme.dart';
import '../utils/currency.dart';
import 'item_form_screen.dart';
import 'lote_form_sheet.dart';

const _unitLabels = {
  'un': 'Unidade',
  'pacote': 'Pacote',
  'garrafa': 'Garrafa',
  'caixa': 'Caixa',
};
String _unitLabel(String? code) => _unitLabels[code] ?? code ?? '';

enum _ScanState {
  scanning,
  lookingUp,
  permissionDenied,
  itemExisting,
  sessionSummary,
}

/// Scanner de item nativo — equivalente a
/// `src/components/inventory/BarcodeScannerModal.vue`, mesma máquina de
/// estados (câmera → lookup no workspace → item existente ou formulário de
/// item novo), só que 100% Flutter (sem depender de câmera dentro da
/// WebView, que nunca funcionou de verdade — ver mobile/README.md).
///
/// Redesenho "Scanner Mobile" (claude.ai/design, projeto
/// 8d242259-b9bd-4061-a12e-76d4ff6b2faf): câmera ocupa a tela inteira,
/// header/painel viram overlays flutuantes sobre ela (nunca mais
/// empurram/espremem a câmera), e usa a paleta Obsidian & Gold do próprio
/// tema (`DomusColors`) em vez do vermelho/verde herdados do modal web.
class ScannerScreen extends StatefulWidget {
  const ScannerScreen({
    super.key,
    required this.workspaceId,
    required this.workspaceName,
  });

  final String workspaceId;
  final String workspaceName;

  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen>
    with SingleTickerProviderStateMixin {
  final _controller = MobileScannerController(
    formats: const [
      BarcodeFormat.ean13,
      BarcodeFormat.ean8,
      BarcodeFormat.upcA,
      BarcodeFormat.upcE,
      BarcodeFormat.code128,
    ],
  );
  final _manualCodeCtrl = TextEditingController();
  late final AnimationController _sweepCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  )..repeat(reverse: true);

  _ScanState _state = _ScanState.scanning;
  bool _handlingCode = false;
  bool _savedAnything = false;
  bool _manualEntryOpen = false;
  String? _permissionMessage;
  String? _pendingEan;
  String? _toast;
  DateTime? _sessionStartedAt;

  Map<String, dynamic>? _foundItem;
  List<Map<String, dynamic>> _foundLotes = [];
  String? _foundItemPhotoUrl;
  // Linha de get_estoque_price_stats do item encontrado; null = sem histórico
  // de preço (bloco "PREÇO / UN" não aparece).
  Map<String, dynamic>? _foundPriceStats;

  // type: 'novo item' | 'lote novo' — mesma distinção da tela de resumo da
  // sessão (redesign, tela 08).
  final List<Map<String, dynamic>> _sessionItems = [];

  @override
  void dispose() {
    _controller.dispose();
    _manualCodeCtrl.dispose();
    _sweepCtrl.dispose();
    super.dispose();
  }

  num get _foundBalance =>
      _foundLotes.fold<num>(0, (sum, l) => sum + (l['quantity'] as num? ?? 0));

  Future<void> _handleCode(String ean) async {
    if (_handlingCode) return;
    _handlingCode = true;
    await _controller.stop();
    setState(() {
      _state = _ScanState.lookingUp;
      _pendingEan = ean;
      _manualEntryOpen = false;
    });
    try {
      final existing = await SupabaseService.client
          .from('estoque_items')
          .select(
            '*, categories:category_resolved(name), estoque_brands(name), estoque_locations(name)',
          )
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
        _sessionStartedAt ??= DateTime.now();
        setState(() {
          _sessionItems.add({
            'name': result.name,
            'quantity': result.quantity,
            'unit': result.unit,
            'type': 'novo item',
            'expiration': result.expiration,
          });
          _toast =
              'Item salvo — ${result.name}, ${result.quantity} ${_unitLabel(result.unit)}';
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
        photoUrl = await SupabaseService.client.storage
            .from('estoque-items')
            .createSignedUrl(imagePath, 300);
      } catch (_) {}
    }

    final priceStats = await _fetchPriceStats(item['id'] as String);

    if (!mounted) return;
    setState(() {
      _foundItem = item;
      _foundLotes = List<Map<String, dynamic>>.from(lotes);
      _foundItemPhotoUrl = photoUrl;
      _foundPriceStats = priceStats;
    });
  }

  /// Preço é informação complementar — falha aqui não pode travar o scanner.
  Future<Map<String, dynamic>?> _fetchPriceStats(String itemId) async {
    try {
      final rows = await SupabaseService.client.rpc(
        'get_estoque_price_stats',
        params: {'p_workspace_id': widget.workspaceId, 'p_item_id': itemId},
      );
      final list = List<Map<String, dynamic>>.from(rows as List);
      return list.isEmpty ? null : list.first;
    } catch (e) {
      debugPrint('[scanner] get_estoque_price_stats falhou: $e');
      return null;
    }
  }

  void _resumeScanning() {
    // Não chama `_controller.start()` aqui: o widget `MobileScanner` já dá
    // autoStart no controller sozinho quando (re)monta (autoStart:true é o
    // default). Um start() manual em cima disso corre contra o autoStart e
    // lança MobileScannerErrorCode.controllerAlreadyInitialized — que o
    // errorBuilder tratava (errado) como "sem câmera". Deixa o widget cuidar
    // disso; erro de permissão de verdade continua caindo no errorBuilder.
    setState(() {
      _foundItem = null;
      _foundLotes = [];
      _foundItemPhotoUrl = null;
      _foundPriceStats = null;
      _pendingEan = null;
      _manualEntryOpen = false;
      _state = _ScanState.scanning;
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
      itemName: _foundItem!['name'] as String?,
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
      itemName: _foundItem!['name'] as String?,
      fromScanner: true,
    );
    await _onLoteResult(result);
  }

  Future<void> _onLoteResult(LoteFormResult? result) async {
    if (result == null) return;
    _savedAnything = true;
    if (result.action == LoteFormAction.savedContinue) {
      _sessionStartedAt ??= DateTime.now();
      setState(() {
        _sessionItems.add({
          'name': _foundItem?['name'] ?? '',
          'quantity': result.quantity ?? 0,
          'unit': _foundItem?['unit'] ?? 'un',
          'type': 'lote novo',
          'expiration': result.expiration,
        });
        _toast =
            'Lote salvo — ${_foundItem?['name']}, ${result.quantity} ${_unitLabel(_foundItem?['unit'] as String?)}';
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

  void _openSessionSummary() {
    _controller.stop();
    setState(() => _state = _ScanState.sessionSummary);
  }

  int get _sessionMinutes {
    if (_sessionStartedAt == null) return 0;
    return DateTime.now().difference(_sessionStartedAt!).inMinutes;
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
        body: switch (_state) {
          _ScanState.itemExisting => SafeArea(child: _buildItemExisting()),
          _ScanState.sessionSummary => SafeArea(child: _buildSessionSummary()),
          _ => _buildCameraScreen(),
        },
      ),
    );
  }

  // ─── Câmera cheia (scanning / lookingUp / permissionDenied) ──────────────

  Widget _buildCameraScreen() {
    return Stack(
      fit: StackFit.expand,
      children: [
        if (_state != _ScanState.permissionDenied)
          Container(
            color: const Color(0xFF201E1D),
            child: MobileScanner(
              controller: _controller,
              onDetect: (capture) {
                final code = capture.barcodes.firstOrNull?.rawValue;
                if (code != null && _state == _ScanState.scanning) {
                  _handleCode(code);
                }
              },
              errorBuilder: (ctx, error, child) {
                // controllerAlreadyInitialized é o autoStart do próprio
                // widget correndo contra um start() ainda em voo (troca
                // rápida de tela) — não é falta de câmera de verdade, e o
                // controller já está (ou já vai ficar) rodando sozinho.
                // Ignora e deixa o próximo rebuild do MobileScanner mostrar
                // a prévia normal.
                if (error.errorCode ==
                    MobileScannerErrorCode.controllerAlreadyInitialized) {
                  return const ColoredBox(color: Color(0xFF201E1D));
                }
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted) return;
                  final isPermission =
                      error.errorCode ==
                      MobileScannerErrorCode.permissionDenied;
                  setState(() {
                    _permissionMessage = isPermission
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
          Container(color: const Color(0xFF201E1D)),

        // Vignette — escurece topo/rodapé pra header e painel ficarem
        // legíveis sobre a câmera, sem cobrir o centro onde mira o código.
        if (_state != _ScanState.permissionDenied)
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    DomusColors.background.withValues(alpha: .82),
                    DomusColors.background.withValues(alpha: 0),
                    DomusColors.background.withValues(alpha: 0),
                    DomusColors.background.withValues(alpha: .9),
                  ],
                  stops: const [0, .22, .58, 1],
                ),
              ),
            ),
          ),

        if (_state == _ScanState.permissionDenied)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(child: _buildPermissionDenied()),
          )
        else ...[
          if (_state != _ScanState.lookingUp)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(bottom: false, child: _buildFloatingHeader()),
            ),
          if (_state == _ScanState.permissionDenied)
            const SizedBox.shrink()
          else
            _buildScanFrame(),
          if (_toast != null && _state == _ScanState.scanning)
            Positioned(
              top: 108,
              left: 16,
              right: 16,
              child: SafeArea(
                bottom: false,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(color: DomusColors.success),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.check_circle,
                        color: Colors.white,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _toast!,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(top: false, child: _buildFloatingBottomPanel()),
          ),
        ],
      ],
    );
  }

  Widget _buildFloatingHeader() {
    final title = _state == _ScanState.lookingUp ? 'Escanear' : 'Escanear';
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
      child: Row(
        children: [
          _HeaderPillButton(icon: Icons.arrow_back_rounded, onTap: _close),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.workspaceName.toUpperCase(),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    letterSpacing: 1.4,
                    color: DomusColors.amber,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
          if (_state == _ScanState.scanning)
            ValueListenableBuilder<MobileScannerState>(
              valueListenable: _controller,
              builder: (context, value, _) {
                final on = value.torchState == TorchState.on;
                return _HeaderPillButton(
                  icon: Icons.bolt_rounded,
                  active: on,
                  onTap: () => _controller.toggleTorch(),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildScanFrame() {
    final lookingUp = _state == _ScanState.lookingUp;
    return Center(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 40),
        child: SizedBox(
          width: 290,
          height: 170,
          child: lookingUp
              ? Container(
                  decoration: BoxDecoration(
                    border: Border.all(color: DomusColors.amber, width: 2),
                    color: DomusColors.amberSubtle,
                  ),
                  alignment: Alignment.center,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    color: DomusColors.amber,
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.check,
                          color: DomusColors.background,
                          size: 18,
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Código lido',
                          style: TextStyle(
                            color: DomusColors.background,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : Stack(
                  clipBehavior: Clip.none,
                  children: [
                    CustomPaint(
                      size: const Size(290, 170),
                      painter: _CornersPainter(),
                    ),
                    Positioned.fill(
                      child: ClipRect(
                        child: AnimatedBuilder(
                          animation: _sweepCtrl,
                          builder: (context, child) {
                            final t = Curves.easeInOut.transform(
                              _sweepCtrl.value,
                            );
                            final y = -58 + (t * 116);
                            return Align(
                              alignment: Alignment.center,
                              child: Transform.translate(
                                offset: Offset(0, y),
                                child: Container(
                                  height: 2,
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: DomusColors.amber,
                                    boxShadow: [
                                      BoxShadow(
                                        color: DomusColors.amber.withValues(
                                          alpha: .7,
                                        ),
                                        blurRadius: 18,
                                        spreadRadius: 2,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildPermissionDenied() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _HeaderPillButton(icon: Icons.arrow_back_rounded, onTap: _close),
              const SizedBox(width: 12),
              const Text(
                'Escanear',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ],
          ),
          const SizedBox(height: 48),
          Container(
            width: 56,
            height: 56,
            color: DomusColors.errorSubtle,
            alignment: Alignment.center,
            child: const Icon(
              Icons.videocam_off_rounded,
              color: DomusColors.error,
              size: 26,
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'Sem acesso à câmera',
            style: TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.w600,
              letterSpacing: -.3,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            _permissionMessage ??
                'Para ler o código de barras o Domus precisa da câmera. Você pode liberar agora ou digitar o código.',
            style: const TextStyle(
              color: Colors.white60,
              fontSize: 14,
              height: 1.55,
            ),
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                shape: const RoundedRectangleBorder(),
                minimumSize: const Size.fromHeight(52),
              ),
              onPressed: _resumeScanning,
              icon: const Icon(Icons.camera_alt_outlined, size: 18),
              label: const Text('Liberar a câmera'),
            ),
          ),
          const SizedBox(height: 24),
          const Row(
            children: [
              Expanded(child: Divider(color: DomusColors.border)),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  'ou',
                  style: TextStyle(color: DomusColors.textMuted, fontSize: 12),
                ),
              ),
              Expanded(child: Divider(color: DomusColors.border)),
            ],
          ),
          const SizedBox(height: 24),
          const Text(
            'CÓDIGO DE BARRAS',
            style: TextStyle(
              fontSize: 10,
              letterSpacing: 1.4,
              color: DomusColors.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            height: 60,
            decoration: BoxDecoration(
              border: Border.all(color: DomusColors.borderStrong),
              color: DomusColors.surface,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _manualCodeCtrl,
              keyboardType: TextInputType.number,
              style: const TextStyle(
                fontSize: 22,
                letterSpacing: 1.5,
                color: Colors.white,
              ),
              decoration: const InputDecoration(
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                hintText: '789 1000 315507',
                isCollapsed: true,
              ),
              onSubmitted: (_) => _submitManualCode(),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                shape: const RoundedRectangleBorder(),
                minimumSize: const Size.fromHeight(52),
              ),
              onPressed: _submitManualCode,
              icon: const Icon(Icons.search_rounded, size: 18),
              label: const Text('Buscar produto'),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Se já negou antes, o Android não pergunta de novo: libere em Ajustes → Apps → Domus → Permissões.',
            style: TextStyle(
              fontSize: 12,
              height: 1.6,
              color: DomusColors.textVeryMuted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFloatingBottomPanel() {
    if (_state == _ScanState.lookingUp) {
      return Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: DomusColors.surface,
          border: Border(top: BorderSide(color: DomusColors.amber, width: 2)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              child: const LinearProgressIndicator(
                minHeight: 4,
                backgroundColor: DomusColors.border,
                color: DomusColors.amber,
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'BUSCANDO PRODUTO',
              style: TextStyle(
                fontSize: 10,
                color: DomusColors.textMuted,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'EAN $_pendingEan',
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: Colors.white,
                letterSpacing: -.2,
              ),
            ),
            const SizedBox(height: 10),
            const Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Consultando Open Food Facts…',
                  style: TextStyle(
                    color: DomusColors.textSecondary,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  shape: const RoundedRectangleBorder(),
                  minimumSize: const Size(0, 48),
                ),
                onPressed: _resumeScanning,
                icon: const Icon(Icons.close_rounded, size: 16),
                label: const Text('Cancelar e escanear de novo'),
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_sessionItems.isNotEmpty) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: DomusColors.surface.withValues(alpha: .92),
                border: Border.all(color: DomusColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'NESTA SESSÃO',
                    style: TextStyle(
                      fontSize: 10,
                      color: DomusColors.textMuted,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text.rich(
                    TextSpan(
                      text:
                          '${_sessionItems.length} ${_sessionItems.length == 1 ? 'item' : 'itens'} · ',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                      children: [
                        TextSpan(
                          text:
                              '+${_sessionItems.fold<num>(0, (s, e) => s + (e['quantity'] as num? ?? 0))} un',
                          style: const TextStyle(color: DomusColors.success),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      shape: const RoundedRectangleBorder(),
                      minimumSize: const Size.fromHeight(44),
                      side: const BorderSide(color: DomusColors.borderStrong),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _openSessionSummary,
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Concluir'),
                        SizedBox(width: 6),
                        Icon(Icons.arrow_forward_rounded, size: 15),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          _manualEntryOpen
              ? Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: DomusColors.surface.withValues(alpha: .92),
                    border: Border.all(color: DomusColors.borderStrong),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _manualCodeCtrl,
                          autofocus: true,
                          keyboardType: TextInputType.number,
                          style: const TextStyle(color: Colors.white),
                          decoration: const InputDecoration(
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            isCollapsed: true,
                            hintText: 'Digite o código',
                          ),
                          onSubmitted: (_) => _submitManualCode(),
                        ),
                      ),
                      IconButton(
                        onPressed: _submitManualCode,
                        icon: const Icon(
                          Icons.search,
                          color: DomusColors.amber,
                        ),
                      ),
                      IconButton(
                        onPressed: () =>
                            setState(() => _manualEntryOpen = false),
                        icon: const Icon(
                          Icons.close,
                          color: DomusColors.textMuted,
                          size: 18,
                        ),
                      ),
                    ],
                  ),
                )
              : InkWell(
                  onTap: () => setState(() => _manualEntryOpen = true),
                  child: Container(
                    height: 52,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: DomusColors.surface.withValues(alpha: .92),
                      border: Border.all(color: DomusColors.borderStrong),
                    ),
                    child: const Row(
                      children: [
                        Icon(
                          Icons.keyboard_alt_outlined,
                          color: DomusColors.textSecondary,
                          size: 19,
                        ),
                        SizedBox(width: 10),
                        Text(
                          'Digitar o código na mão',
                          style: TextStyle(
                            color: DomusColors.textMuted,
                            fontSize: 15,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
        ],
      ),
    );
  }

  // ─── Item já existe (bottom sheet sobre a câmera dimmed) ─────────────────

  Widget _buildItemExisting() {
    final item = _foundItem!;
    return Stack(
      children: [
        Positioned(
          top: 8,
          left: 14,
          child: _HeaderPillButton(
            icon: Icons.close_rounded,
            dark: true,
            onTap: _close,
          ),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: Container(
            constraints: const BoxConstraints(maxHeight: 620),
            decoration: const BoxDecoration(
              color: DomusColors.surface,
              border: Border(top: BorderSide(color: DomusColors.border)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 40,
                  height: 4,
                  color: DomusColors.borderStrong,
                ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'JÁ NO SEU ESTOQUE',
                        style: TextStyle(
                          fontSize: 10,
                          letterSpacing: 1.2,
                          color: DomusColors.textMuted,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        color: DomusColors.amber,
                        child: const Text(
                          'EAN IGUAL',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: DomusColors.background,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Container(
                              width: 72,
                              height: 72,
                              color: DomusColors.background,
                              alignment: Alignment.center,
                              child: _foundItemPhotoUrl != null
                                  ? Image.network(
                                      _foundItemPhotoUrl!,
                                      fit: BoxFit.contain,
                                    )
                                  : const Icon(
                                      Icons.inventory_2_outlined,
                                      color: DomusColors.textVeryMuted,
                                    ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    item['name'] as String? ?? '',
                                    style: const TextStyle(
                                      fontSize: 19,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    [
                                      (item['estoque_brands'] as Map?)?['name'],
                                      (item['estoque_locations']
                                          as Map?)?['name'],
                                    ].whereType<String>().join(' · '),
                                    style: const TextStyle(
                                      color: DomusColors.textSecondary,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Container(
                          decoration: const BoxDecoration(
                            border: Border.symmetric(
                              horizontal: BorderSide(color: DomusColors.border),
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 14,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Text(
                                        'SALDO ATUAL',
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: DomusColors.textMuted,
                                          letterSpacing: 1.2,
                                        ),
                                      ),
                                      Text.rich(
                                        TextSpan(
                                          text: '$_foundBalance ',
                                          style: const TextStyle(
                                            fontSize: 26,
                                            fontWeight: FontWeight.w600,
                                            color: Colors.white,
                                            letterSpacing: -.3,
                                          ),
                                          children: [
                                            TextSpan(
                                              text: _unitLabel(
                                                item['unit'] as String?,
                                              ),
                                              style: const TextStyle(
                                                fontSize: 13,
                                                color: DomusColors.textMuted,
                                                fontWeight: FontWeight.normal,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              Container(
                                width: 1,
                                height: 48,
                                color: DomusColors.border,
                              ),
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.only(
                                    left: 18,
                                    top: 14,
                                    bottom: 14,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Text(
                                        'MÍNIMO / LOTES',
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: DomusColors.textMuted,
                                          letterSpacing: 1.2,
                                        ),
                                      ),
                                      Text(
                                        'mín. ${item['min_quantity'] ?? 0} · ${_foundLotes.length} lotes',
                                        style: const TextStyle(
                                          fontSize: 15,
                                          color: DomusColors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (_foundPriceStats != null) ...[
                          const SizedBox(height: 12),
                          _buildPriceStats(_foundPriceStats!),
                        ],
                        const SizedBox(height: 16),
                        const Text(
                          'LOTES — TOQUE PARA EDITAR',
                          style: TextStyle(
                            fontSize: 10,
                            color: DomusColors.textMuted,
                            letterSpacing: 1.2,
                          ),
                        ),
                        if (_foundLotes.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 16),
                            child: Text(
                              'Nenhum lote aberto. Crie um lote novo pra dar entrada.',
                              style: TextStyle(color: DomusColors.textMuted),
                            ),
                          )
                        else
                          ..._buildLoteRows(item),
                        const SizedBox(height: 8),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
                  child: Column(
                    children: [
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            shape: const RoundedRectangleBorder(),
                            minimumSize: const Size.fromHeight(52),
                          ),
                          onPressed: _openNewLote,
                          icon: const Icon(Icons.add),
                          label: const Text('Dar entrada em novo lote'),
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            shape: const RoundedRectangleBorder(),
                            minimumSize: const Size.fromHeight(52),
                          ),
                          onPressed: _resumeScanning,
                          icon: const Icon(
                            Icons.qr_code_scanner_rounded,
                            size: 18,
                          ),
                          label: const Text('Escanear outro'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _buildLoteRows(Map<String, dynamic> item) {
    String? soonestId;
    final withExpiry =
        _foundLotes.where((l) => l['expiration_date'] != null).toList()..sort(
          (a, b) => (a['expiration_date'] as String).compareTo(
            b['expiration_date'] as String,
          ),
        );
    if (withExpiry.isNotEmpty) soonestId = withExpiry.first['id'] as String?;

    return _foundLotes.map((lote) {
      final isSoonest = lote['id'] == soonestId;
      return InkWell(
        onTap: () => _editLote(lote),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: DomusColors.border)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${lote['quantity']} ${_unitLabel(item['unit'] as String?)}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                        color: Colors.white,
                      ),
                    ),
                    if (lote['expiration_date'] != null)
                      Padding(
                        padding: const EdgeInsets.only(left: 10),
                        child: Text(
                          'vence ${lote['expiration_date']}${isSoonest ? ' · 1º' : ''}',
                          style: TextStyle(
                            fontSize: 12,
                            color: isSoonest
                                ? DomusColors.error
                                : DomusColors.textMuted,
                          ),
                        ),
                      )
                    else
                      const Padding(
                        padding: EdgeInsets.only(left: 10),
                        child: Text(
                          'sem validade',
                          style: TextStyle(
                            fontSize: 12,
                            color: DomusColors.textMuted,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Text(
                  (toNum(lote['unit_price']) ?? 0) > 0
                      ? '${formatBrl(lote['unit_price'])}/un'
                      : 'sem preço',
                  style: TextStyle(
                    fontSize: 13,
                    color: (toNum(lote['unit_price']) ?? 0) > 0
                        ? DomusColors.textSecondary
                        : DomusColors.textVeryMuted,
                  ),
                ),
              ),
              const Icon(
                Icons.edit_outlined,
                size: 15,
                color: DomusColors.textVeryMuted,
              ),
            ],
          ),
        ),
      );
    }).toList();
  }

  /// Bloco "PREÇO / UN" — atual (últimos 90d), mediana, menor e maior.
  Widget _buildPriceStats(Map<String, dynamic> stats) {
    final current = toNum(stats['current_price']);
    final median = toNum(stats['median_price']) ?? 0;
    final diff = current != null && median > 0 ? (current - median) / median * 100 : null;

    Widget cell(String label, num? value, Color color) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontSize: 11, color: DomusColors.textMuted)),
              const SizedBox(height: 2),
              Text(
                value == null ? '—' : formatBrlNumber(value),
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: value == null ? DomusColors.textVeryMuted : color),
              ),
            ],
          ),
        );

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(border: Border.all(color: DomusColors.border)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('PREÇO / UN (R\$)', style: TextStyle(fontSize: 10, color: DomusColors.textMuted, letterSpacing: 1.2)),
              const Spacer(),
              if (diff != null && diff.abs() >= 0.05)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  color: diff > 0 ? DomusColors.amberSubtle : DomusColors.successSubtle,
                  child: Text(
                    '${diff > 0 ? '+' : '−'}${formatBrlNumber(diff.abs(), decimals: 1)}% vs mediana',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: diff > 0 ? DomusColors.amber : DomusColors.success),
                  ),
                )
              else if (current == null)
                const Text('sem compra em 90 dias', style: TextStyle(fontSize: 11, color: DomusColors.textMuted)),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              cell('Atual', current, DomusColors.amber),
              cell('Mediana', median, Colors.white),
              cell('Menor', toNum(stats['min_price']), DomusColors.success),
              cell('Maior', toNum(stats['max_price']), DomusColors.error),
            ],
          ),
        ],
      ),
    );
  }

  // ─── Resumo da sessão (novo — tela 08 do redesign) ────────────────────────

  Widget _buildSessionSummary() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Text(
                'SESSÃO DE ESCANEAMENTO',
                style: TextStyle(
                  fontSize: 10,
                  color: DomusColors.textMuted,
                  letterSpacing: 1.2,
                ),
              ),
              const Spacer(),
              IconButton(
                onPressed: _close,
                icon: const Icon(
                  Icons.close_rounded,
                  color: DomusColors.textSecondary,
                ),
              ),
            ],
          ),
          Text(
            '${_sessionItems.length} ${_sessionItems.length == 1 ? 'item entrou' : 'itens entraram'}',
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w600,
              color: Colors.white,
              letterSpacing: -.3,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'em $_sessionMinutes min · ${widget.workspaceName}',
            style: const TextStyle(
              fontSize: 14,
              color: DomusColors.textSecondary,
            ),
          ),
          const SizedBox(height: 26),
          Container(
            padding: const EdgeInsets.only(bottom: 8),
            decoration: const BoxDecoration(
              border: Border(
                bottom: BorderSide(color: DomusColors.border, width: 2),
              ),
            ),
            child: const Text(
              'O QUE ENTROU',
              style: TextStyle(
                fontSize: 10,
                color: DomusColors.textMuted,
                letterSpacing: 1.2,
              ),
            ),
          ),
          Expanded(
            child: ListView.separated(
              itemCount: _sessionItems.length,
              separatorBuilder: (context, index) =>
                  const Divider(color: DomusColors.border, height: 1),
              itemBuilder: (context, i) {
                final entry = _sessionItems[i];
                final expiration = entry['expiration'] as String?;
                final subtitle = expiration != null
                    ? '${entry['type']} · vence $expiration'
                    : entry['type'] as String;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              entry['name'] as String,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              subtitle,
                              style: const TextStyle(
                                fontSize: 12,
                                color: DomusColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        '+${entry['quantity']} ${_unitLabel(entry['unit'] as String?)}',
                        style: const TextStyle(
                          color: DomusColors.success,
                          fontWeight: FontWeight.w600,
                          fontSize: 15,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                shape: const RoundedRectangleBorder(),
                minimumSize: const Size.fromHeight(52),
              ),
              onPressed: _close,
              icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
              label: const Text('Concluir e voltar para Itens'),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                shape: const RoundedRectangleBorder(),
                minimumSize: const Size.fromHeight(52),
              ),
              onPressed: _resumeScanning,
              icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
              label: const Text('Continuar escaneando'),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeaderPillButton extends StatelessWidget {
  const _HeaderPillButton({
    required this.icon,
    required this.onTap,
    this.active = false,
    this.dark = false,
  });

  final IconData icon;
  final VoidCallback onTap;
  final bool active;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: active
              ? DomusColors.amberSubtle
              : (dark
                    ? DomusColors.surface
                    : Colors.white.withValues(alpha: .08)),
          border: Border.all(
            color: active
                ? DomusColors.amber.withValues(alpha: .45)
                : (dark
                      ? DomusColors.border
                      : Colors.white.withValues(alpha: .14)),
          ),
        ),
        alignment: Alignment.center,
        child: Icon(
          icon,
          color: active ? DomusColors.amber : Colors.white,
          size: 20,
        ),
      ),
    );
  }
}

class _CornersPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = DomusColors.amber
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.butt;
    const len = 34.0;
    canvas.drawLine(const Offset(0, 0), const Offset(len, 0), paint);
    canvas.drawLine(const Offset(0, 0), const Offset(0, len), paint);
    canvas.drawLine(Offset(size.width, 0), Offset(size.width - len, 0), paint);
    canvas.drawLine(Offset(size.width, 0), Offset(size.width, len), paint);
    canvas.drawLine(Offset(0, size.height), Offset(len, size.height), paint);
    canvas.drawLine(
      Offset(0, size.height),
      Offset(0, size.height - len),
      paint,
    );
    canvas.drawLine(
      Offset(size.width, size.height),
      Offset(size.width - len, size.height),
      paint,
    );
    canvas.drawLine(
      Offset(size.width, size.height),
      Offset(size.width, size.height - len),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

extension _FirstOrNull<T> on List<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
