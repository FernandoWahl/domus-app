import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/supabase_service.dart';
import '../theme/domus_theme.dart';

const _unitOptions = [
  {'value': 'un', 'label': 'Unidade'},
  {'value': 'pacote', 'label': 'Pacote'},
  {'value': 'garrafa', 'label': 'Garrafa'},
  {'value': 'caixa', 'label': 'Caixa'},
];

enum ItemFormOutcome { savedContinue, saved }

class ItemFormResult {
  const ItemFormResult({required this.outcome, required this.name, required this.quantity, required this.unit, this.expiration});
  final ItemFormOutcome outcome;
  final String name;
  final num quantity;
  final String unit;
  final String? expiration;
}

String _fmtDate(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String _fmtDateBr(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Formulário nativo de item novo — equivalente a
/// `src/components/inventory/ItemModal.vue` quando aberto a partir do
/// scanner (`initialEan` sempre presente nesse caso, dispara a busca no
/// Open Food Facts sozinho, igual ao Vue).
///
/// Redesenho "Scanner Mobile": vira wizard de 2 etapas — "O essencial"
/// (quantidade/unidade/validade/marca/categoria/local, o que resolve 90%
/// dos scans) e "Detalhes" (foto/tags/mínimo/notas, opcional). Salvar já
/// funciona na etapa 1 pra quem não precisa do resto.
class ItemFormScreen extends StatefulWidget {
  const ItemFormScreen({
    super.key,
    required this.workspaceId,
    required this.workspaceName,
    required this.initialEan,
  });

  final String workspaceId;
  final String workspaceName;
  final String initialEan;

  @override
  State<ItemFormScreen> createState() => _ItemFormScreenState();
}

class _ItemFormScreenState extends State<ItemFormScreen> {
  final _nameCtrl = TextEditingController();
  final _eanCtrl = TextEditingController();
  final _minQuantityCtrl = TextEditingController(text: '0');
  final _notesCtrl = TextEditingController();
  final _initialQuantityCtrl = TextEditingController(text: '1');

  int _step = 1;

  String _unit = 'un';
  String? _brandId;
  String? _categoryId;
  String? _locationId;
  final Set<String> _tagIds = {};
  DateTime? _initialExpiration;
  DateTime _purchasedAt = DateTime.now();

  String _source = 'manual';
  String? _productCatalogId;
  Map<String, dynamic>? _pendingOffNutritionUpdate;

  List<Map<String, dynamic>> _brands = [];
  List<Map<String, dynamic>> _categories = [];
  List<Map<String, dynamic>> _locations = [];
  List<Map<String, dynamic>> _tags = [];

  String? _pendingPhotoUrl; // foto do OFF, ainda não baixada/upada
  File? _pendingPhotoFile; // foto escolhida manualmente

  bool _loadingLookup = true;
  bool _searchingEan = false;
  bool _eanFound = false;
  String _eanLookupMessage = '';
  bool _aiAvailable = false;
  bool _aiSuggestingCategory = false;
  bool _aiSuggestingLocation = false;
  bool _aiSuggestingTags = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _eanCtrl.text = widget.initialEan;
    _bootstrap();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _eanCtrl.dispose();
    _minQuantityCtrl.dispose();
    _notesCtrl.dispose();
    _initialQuantityCtrl.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    await Future.wait([
      _fetchBrands(),
      _fetchCategories(),
      _fetchLocations(),
      _fetchTags(),
      _fetchAiAvailability(),
    ]);
    await _searchByEan();
    if (mounted) setState(() => _loadingLookup = false);
  }

  Future<void> _fetchBrands() async {
    final data = await SupabaseService.client
        .from('estoque_brands')
        .select('id, name')
        .eq('workspace_id', widget.workspaceId)
        .order('name');
    if (mounted) setState(() => _brands = List<Map<String, dynamic>>.from(data));
  }

  Future<void> _fetchCategories() async {
    final data = await SupabaseService.client
        .from('categories_resolved')
        .select('id, name, parent_id, is_hidden')
        .eq('type', 'estoque')
        .eq('workspace_id', widget.workspaceId);
    // Categoria padrão oculta no workspace sai das opções — exceto a que o
    // item já usa (senão o seletor ficaria sem o valor atual).
    final rows = List<Map<String, dynamic>>.from(data)
        .where((c) => c['is_hidden'] != true || c['id'] == _categoryId)
        .toList();
    if (mounted) setState(() => _categories = rows);
  }

  Future<void> _fetchLocations() async {
    final data = await SupabaseService.client
        .from('estoque_locations')
        .select('id, name')
        .eq('workspace_id', widget.workspaceId)
        .order('name');
    if (mounted) setState(() => _locations = List<Map<String, dynamic>>.from(data));
  }

  Future<void> _fetchTags() async {
    final data = await SupabaseService.client
        .from('tags')
        .select('id, name, color')
        .eq('workspace_id', widget.workspaceId)
        .order('name');
    if (mounted) setState(() => _tags = List<Map<String, dynamic>>.from(data));
  }

  Future<void> _fetchAiAvailability() async {
    try {
      final res = await SupabaseService.client.functions.invoke(
        'openrouter-credentials',
        body: {'action': 'status', 'workspaceId': widget.workspaceId},
      );
      final data = res.data as Map<String, dynamic>?;
      if (mounted) setState(() => _aiAvailable = data?['configured'] == true);
    } catch (_) {
      if (mounted) setState(() => _aiAvailable = false);
    }
  }

  Future<String?> _resolveBrandByName(String name) async {
    final existing = _brands.firstWhere(
      (b) => (b['name'] as String).toLowerCase() == name.toLowerCase(),
      orElse: () => const {},
    );
    if (existing.isNotEmpty) return existing['id'] as String;
    try {
      final data = await SupabaseService.client
          .from('estoque_brands')
          .insert({'workspace_id': widget.workspaceId, 'name': name})
          .select('id, name')
          .single();
      setState(() {
        _brands = [..._brands, data]..sort((a, b) => (a['name'] as String).compareTo(b['name'] as String));
      });
      return data['id'] as String;
    } catch (_) {
      return null;
    }
  }

  Future<void> _searchByEan() async {
    final ean = _eanCtrl.text.trim();
    if (ean.isEmpty) return;
    setState(() {
      _searchingEan = true;
      _eanLookupMessage = '';
    });
    try {
      final res = await SupabaseService.client.functions.invoke('estoque-product-lookup', body: {'ean': ean});
      final result = res.data as Map<String, dynamic>;
      final found = result['found'] == true;
      final nowIso = DateTime.now().toIso8601String();

      if (!found) {
        setState(() {
          _eanFound = false;
          _eanLookupMessage = 'Produto não encontrado — preencha os campos manualmente.';
          _source = 'manual';
          _productCatalogId = null;
        });
        _pendingOffNutritionUpdate = {
          'off_nutrition': {'found': false},
          'off_nutrition_fetched_at': nowIso,
        };
        return;
      }

      final name = result['name'] as String?;
      final brand = result['brand'] as String?;
      final imageUrl = result['image_url'] as String?;

      if (_nameCtrl.text.trim().isEmpty && name != null) _nameCtrl.text = name;
      if (_brandId == null && brand != null && brand.isNotEmpty) {
        _brandId = await _resolveBrandByName(brand);
      }
      if (imageUrl != null && _pendingPhotoFile == null) _pendingPhotoUrl = imageUrl;

      final offNutrition = result['off_nutrition'];
      _pendingOffNutritionUpdate = {
        'off_nutrition': offNutrition != null ? {'found': true, ...offNutrition as Map<String, dynamic>} : {'found': false},
        'off_nutrition_fetched_at': nowIso,
      };

      setState(() {
        _source = (result['source'] as String?) ?? 'manual';
        _productCatalogId = result['product_catalog_id'] as String?;
        _eanFound = true;
        _eanLookupMessage = 'Encontrado: ${name ?? 'produto sem nome'}.';
      });
    } catch (_) {
      setState(() {
        _eanFound = false;
        _eanLookupMessage = 'Erro ao consultar a API — preencha manualmente.';
      });
    } finally {
      if (mounted) setState(() => _searchingEan = false);
    }
  }

  Future<void> _createBrand() async {
    final name = await _promptName('Nova marca');
    if (name == null || name.trim().isEmpty) return;
    try {
      final data = await SupabaseService.client
          .from('estoque_brands')
          .insert({'workspace_id': widget.workspaceId, 'name': name.trim()})
          .select('id, name')
          .single();
      setState(() {
        _brands = [..._brands, data]..sort((a, b) => (a['name'] as String).compareTo(b['name'] as String));
        _brandId = data['id'] as String;
      });
    } catch (_) {
      _showError('Não foi possível criar a marca (nome já existe?).');
    }
  }

  Future<void> _createLocation() async {
    final name = await _promptName('Nova localização');
    if (name == null || name.trim().isEmpty) return;
    try {
      final data = await SupabaseService.client
          .from('estoque_locations')
          .insert({'workspace_id': widget.workspaceId, 'name': name.trim()})
          .select('id, name')
          .single();
      setState(() {
        _locations = [..._locations, data]..sort((a, b) => (a['name'] as String).compareTo(b['name'] as String));
        _locationId = data['id'] as String;
      });
    } catch (_) {
      _showError('Não foi possível criar a localização (nome já existe?).');
    }
  }

  Future<String?> _promptName(String title) {
    final ctrl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DomusColors.surface,
        shape: const RoundedRectangleBorder(),
        title: Text(title),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(shape: const RoundedRectangleBorder()),
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('Criar'),
          ),
        ],
      ),
    );
  }

  String get _brandName => _brands.firstWhere((b) => b['id'] == _brandId, orElse: () => const {})['name'] as String? ?? '';

  Future<void> _suggestCategory() async {
    if (_nameCtrl.text.trim().isEmpty) return;
    setState(() => _aiSuggestingCategory = true);
    try {
      final res = await SupabaseService.client.functions.invoke('suggest-estoque-item-category', body: {
        'workspaceId': widget.workspaceId,
        'name': _nameCtrl.text.trim(),
        'brand': _brandName,
        'notes': _notesCtrl.text.trim(),
      });
      final data = res.data as Map<String, dynamic>?;
      final categoryId = data?['categoryId'] as String?;
      if (categoryId != null) {
        setState(() => _categoryId = categoryId);
      } else {
        _showError('IA não encontrou uma categoria adequada pra esse item.');
      }
    } catch (_) {
      _showError('Erro ao sugerir categoria por IA.');
    } finally {
      if (mounted) setState(() => _aiSuggestingCategory = false);
    }
  }

  Future<void> _suggestLocation() async {
    if (_nameCtrl.text.trim().isEmpty || _locations.isEmpty) return;
    setState(() => _aiSuggestingLocation = true);
    try {
      final res = await SupabaseService.client.functions.invoke('suggest-estoque-item-location', body: {
        'workspaceId': widget.workspaceId,
        'name': _nameCtrl.text.trim(),
        'brand': _brandName,
        'notes': _notesCtrl.text.trim(),
      });
      final data = res.data as Map<String, dynamic>?;
      final locationId = data?['locationId'] as String?;
      if (locationId != null) {
        setState(() => _locationId = locationId);
      } else {
        _showError('IA não encontrou uma localização adequada pra esse item.');
      }
    } catch (_) {
      _showError('Erro ao sugerir localização por IA.');
    } finally {
      if (mounted) setState(() => _aiSuggestingLocation = false);
    }
  }

  Future<void> _suggestTags() async {
    if (_nameCtrl.text.trim().isEmpty) return;
    setState(() => _aiSuggestingTags = true);
    try {
      final res = await SupabaseService.client.functions.invoke('suggest-estoque-item-tags', body: {
        'workspaceId': widget.workspaceId,
        'name': _nameCtrl.text.trim(),
        'brand': _brandName,
        'notes': _notesCtrl.text.trim(),
      });
      final data = res.data as Map<String, dynamic>?;
      final suggested = (data?['tags'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      if (suggested.isEmpty) {
        _showError('IA não encontrou (ou não criou) nenhuma tag adequada pra esse item.');
        return;
      }
      setState(() {
        for (final tag in suggested) {
          if (!_tags.any((t) => t['id'] == tag['id'])) {
            _tags = [..._tags, {'id': tag['id'], 'name': tag['name'], 'color': '#64748b'}];
          }
          _tagIds.add(tag['id'] as String);
        }
      });
    } catch (_) {
      _showError('Erro ao sugerir tags por IA.');
    } finally {
      if (mounted) setState(() => _aiSuggestingTags = false);
    }
  }

  Future<void> _pickPhoto() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: DomusColors.surface,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined, color: DomusColors.textSecondary),
              title: const Text('Câmera'),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined, color: DomusColors.textSecondary),
              title: const Text('Galeria'),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;
    final picked = await ImagePicker().pickImage(source: source, imageQuality: 85);
    if (picked == null) return;
    setState(() {
      _pendingPhotoFile = File(picked.path);
      _pendingPhotoUrl = null; // escolha manual substitui a sugestão do OFF
    });
  }

  void _removePhoto() {
    setState(() {
      _pendingPhotoFile = null;
      _pendingPhotoUrl = null;
    });
  }

  Future<String?> _uploadPendingPhoto(String itemId) async {
    try {
      if (_pendingPhotoFile != null) {
        final bytes = await _pendingPhotoFile!.readAsBytes();
        final path = '${widget.workspaceId}/$itemId/${DateTime.now().millisecondsSinceEpoch}-foto.jpg';
        await SupabaseService.client.storage.from('estoque-items').uploadBinary(
              path,
              bytes,
              fileOptions: const FileOptions(upsert: true, contentType: 'image/jpeg'),
            );
        await SupabaseService.client.from('estoque_items').update({'image_path': path}).eq('id', itemId);
        return path;
      }
      if (_pendingPhotoUrl != null) {
        final res = await SupabaseService.client.functions.invoke('fetch-remote-image', body: {'url': _pendingPhotoUrl});
        final data = res.data as Map<String, dynamic>;
        final contentType = data['contentType'] as String?;
        if (!['image/jpeg', 'image/png', 'image/webp'].contains(contentType)) return null;
        final bytes = base64Decode(data['base64'] as String);
        if (bytes.length > 5 * 1024 * 1024) return null;
        final path = '${widget.workspaceId}/$itemId/${DateTime.now().millisecondsSinceEpoch}-openfoodfacts.jpg';
        await SupabaseService.client.storage.from('estoque-items').uploadBinary(
              path,
              bytes,
              fileOptions: const FileOptions(upsert: true, contentType: 'image/jpeg'),
            );
        await SupabaseService.client.from('estoque_items').update({'image_path': path}).eq('id', itemId);
        return path;
      }
    } catch (_) {
      // best-effort — foto é bônus, não trava a criação do item
    }
    return null;
  }

  // A RPC upsert_estoque_item_with_lote não aceita data de compra do lote
  // inicial (só quantidade/validade) — mesma limitação do ItemModal.vue web.
  // Se o usuário mudou "Comprado em" da data de hoje, corrige com um update
  // best-effort no lote recém-criado (busca o mais novo do item).
  Future<void> _applyPurchasedAtIfChanged(String itemId) async {
    if (_fmtDate(_purchasedAt) == _fmtDate(DateTime.now())) return;
    try {
      final lote = await SupabaseService.client
          .from('estoque_lotes')
          .select('id')
          .eq('item_id', itemId)
          .order('created_at', ascending: false)
          .limit(1)
          .maybeSingle();
      if (lote != null) {
        await SupabaseService.client.from('estoque_lotes').update({'purchased_at': _fmtDate(_purchasedAt)}).eq('id', lote['id'] as String);
      }
    } catch (_) {
      // best-effort
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  num get _initialQuantity => num.tryParse(_initialQuantityCtrl.text.replaceAll(',', '.')) ?? 0;
  num get _minQuantity => num.tryParse(_minQuantityCtrl.text.replaceAll(',', '.')) ?? 0;

  void _bumpQuantity(num delta) {
    final next = (_initialQuantity + delta).clamp(0, 999999);
    setState(() => _initialQuantityCtrl.text = next == next.roundToDouble() ? next.toInt().toString() : next.toString());
  }

  Future<void> _save({required bool continueScanning}) async {
    if (_nameCtrl.text.trim().isEmpty) {
      _showError('Preencha o nome do item.');
      return;
    }
    setState(() => _saving = true);
    try {
      final itemId = await SupabaseService.client.rpc('upsert_estoque_item_with_lote', params: {
        'p_item_id': null,
        'p_workspace_id': widget.workspaceId,
        'p_name': _nameCtrl.text.trim(),
        'p_brand_id': _brandId,
        'p_ean': _eanCtrl.text.trim().isEmpty ? null : _eanCtrl.text.trim(),
        'p_unit': _unit,
        'p_category_id': _categoryId,
        'p_product_catalog_id': _productCatalogId,
        'p_source': _source,
        'p_min_quantity': _minQuantity,
        'p_notes': _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim(),
        'p_image_path': null,
        'p_initial_quantity': _initialQuantity,
        'p_expiration_date': _initialExpiration == null ? null : _fmtDate(_initialExpiration!),
        'p_location_id': _locationId,
      }) as String;

      await SupabaseService.client.from('estoque_item_tags').delete().eq('item_id', itemId);
      if (_tagIds.isNotEmpty) {
        await SupabaseService.client
            .from('estoque_item_tags')
            .insert(_tagIds.map((id) => {'item_id': itemId, 'tag_id': id}).toList());
      }

      await _uploadPendingPhoto(itemId);
      await _applyPurchasedAtIfChanged(itemId);

      if (_pendingOffNutritionUpdate != null) {
        await SupabaseService.client.from('estoque_items').update(_pendingOffNutritionUpdate!).eq('id', itemId);
      }

      if (!mounted) return;
      Navigator.of(context).pop(ItemFormResult(
        outcome: continueScanning ? ItemFormOutcome.savedContinue : ItemFormOutcome.saved,
        name: _nameCtrl.text.trim(),
        quantity: _initialQuantity,
        unit: _unit,
        expiration: _initialExpiration == null ? null : _fmtDateBr(_initialExpiration!),
      ));
    } catch (e) {
      _showError('Não foi possível salvar o item.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DomusColors.background,
      body: _loadingLookup
          ? const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 12),
                  Text('Buscando dados do produto…', style: TextStyle(color: DomusColors.textSecondary)),
                ],
              ),
            )
          : SafeArea(
              child: Column(
                children: [
                  _buildStepHeader(),
                  Expanded(child: _step == 1 ? _buildStep1() : _buildStep2()),
                  _buildFooter(),
                ],
              ),
            ),
    );
  }

  Widget _buildStepHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _step == 1 ? 'ETAPA 1 DE 2 · O ESSENCIAL' : 'ETAPA 2 DE 2 · DETALHES',
                style: const TextStyle(fontSize: 10, letterSpacing: 1.2, color: DomusColors.textSecondary),
              ),
              IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: () => _step == 1 ? Navigator.of(context).pop() : setState(() => _step = 1),
                icon: Icon(_step == 1 ? Icons.close_rounded : Icons.arrow_back_rounded, color: DomusColors.textSecondary, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: Container(height: 3, color: DomusColors.amber)),
              const SizedBox(width: 4),
              Expanded(child: Container(height: 3, color: _step == 2 ? DomusColors.amber : DomusColors.border)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFooter() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
      child: _step == 1
          ? Column(
              children: [
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(shape: const RoundedRectangleBorder(), minimumSize: const Size.fromHeight(52)),
                    onPressed: _saving ? null : () => _save(continueScanning: true),
                    icon: _saving
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.qr_code_scanner_rounded, size: 18),
                    label: const Text('Salvar e escanear próximo'),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(shape: const RoundedRectangleBorder(), minimumSize: const Size.fromHeight(52)),
                    onPressed: () => setState(() => _step = 2),
                    icon: const Icon(Icons.tune_rounded, size: 18),
                    label: const Text('Mais detalhes'),
                  ),
                ),
              ],
            )
          : Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(shape: const RoundedRectangleBorder(), minimumSize: const Size.fromHeight(52)),
                    onPressed: _saving ? null : () => _save(continueScanning: false),
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: const Text('Salvar'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(shape: const RoundedRectangleBorder(), minimumSize: const Size.fromHeight(52)),
                    onPressed: _saving ? null : () => _save(continueScanning: true),
                    icon: _saving
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.qr_code_scanner_rounded, size: 18),
                    label: const Text('Salvar e escanear'),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildStep1() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 76,
              height: 76,
              decoration: const BoxDecoration(color: DomusColors.surface),
              alignment: Alignment.center,
              clipBehavior: Clip.antiAlias,
              child: _pendingPhotoFile != null
                  ? Image.file(_pendingPhotoFile!, fit: BoxFit.cover)
                  : _pendingPhotoUrl != null
                      ? Image.network(_pendingPhotoUrl!, fit: BoxFit.cover)
                      : const Icon(Icons.inventory_2_outlined, color: DomusColors.textVeryMuted, size: 28),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_eanFound)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                      color: DomusColors.successSubtle,
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.check, color: DomusColors.success, size: 11),
                          SizedBox(width: 4),
                          Text('OPEN FOOD FACTS', style: TextStyle(color: DomusColors.success, fontSize: 10, fontWeight: FontWeight.bold, letterSpacing: .5)),
                        ],
                      ),
                    ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _nameCtrl,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: Colors.white),
                    decoration: const InputDecoration(border: InputBorder.none, isCollapsed: true, hintText: 'Nome do produto *'),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _eanCtrl,
                          style: const TextStyle(fontSize: 12, color: DomusColors.textMuted),
                          decoration: const InputDecoration(border: InputBorder.none, isCollapsed: true, hintText: 'EAN'),
                        ),
                      ),
                      if (_searchingEan) const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2)),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        if (_eanLookupMessage.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(_eanLookupMessage, style: TextStyle(fontSize: 12, color: _eanFound ? DomusColors.success : DomusColors.textMuted)),
          ),

        const SizedBox(height: 26),
        const Text('QUANTIDADE QUE ENTROU', style: TextStyle(fontSize: 10, letterSpacing: 1.2, color: DomusColors.textSecondary)),
        const SizedBox(height: 8),
        Container(
          height: 64,
          decoration: BoxDecoration(border: Border.all(color: DomusColors.borderStrong)),
          child: Row(
            children: [
              _StepperButton(icon: Icons.remove_rounded, onTap: () => _bumpQuantity(-1)),
              Expanded(
                child: Container(
                  color: DomusColors.surface,
                  alignment: Alignment.center,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(_initialQuantityCtrl.text, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w600, color: Colors.white, letterSpacing: -.5)),
                      const SizedBox(width: 8),
                      Text(_unitLabelOf(_unit), style: const TextStyle(fontSize: 14, color: DomusColors.textMuted)),
                    ],
                  ),
                ),
              ),
              _StepperButton(icon: Icons.add_rounded, onTap: () => _bumpQuantity(1), highlighted: true),
            ],
          ),
        ),
        const SizedBox(height: 1),
        Row(
          children: _unitOptions.map((u) {
            final selected = _unit == u['value'];
            return Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _unit = u['value']!),
                child: Container(
                  margin: const EdgeInsets.only(right: 1),
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  color: selected ? DomusColors.amber : DomusColors.surface,
                  alignment: Alignment.center,
                  child: Text(
                    u['label']!,
                    style: TextStyle(fontSize: 13, fontWeight: selected ? FontWeight.w600 : FontWeight.normal, color: selected ? DomusColors.background : DomusColors.textSecondary),
                  ),
                ),
              ),
            );
          }).toList(),
        ),

        const SizedBox(height: 22),
        const Text('VALIDADE', style: TextStyle(fontSize: 10, letterSpacing: 1.2, color: DomusColors.textSecondary)),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _initialExpiration ?? DateTime.now(),
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100),
                  );
                  if (picked != null) setState(() => _initialExpiration = picked);
                },
                child: Container(
                  height: 52,
                  decoration: BoxDecoration(border: Border.all(color: DomusColors.borderStrong), color: DomusColors.surface),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    children: [
                      const Icon(Icons.calendar_today_rounded, color: DomusColors.amber, size: 16),
                      const SizedBox(width: 10),
                      Text(
                        _initialExpiration == null ? 'Selecionar data' : _fmtDateBr(_initialExpiration!),
                        style: TextStyle(fontSize: 15, color: _initialExpiration == null ? DomusColors.textMuted : Colors.white),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (_initialExpiration != null) ...[
              const SizedBox(width: 1),
              InkWell(
                onTap: () => setState(() => _initialExpiration = null),
                child: Container(
                  width: 90,
                  height: 52,
                  color: DomusColors.surface,
                  alignment: Alignment.center,
                  child: const Text('Sem data', style: TextStyle(fontSize: 13, color: DomusColors.textMuted)),
                ),
              ),
            ],
          ],
        ),

        const SizedBox(height: 22),
        _buildDropdownWithCreate(label: 'Marca', value: _brandId, options: _brands, onChanged: (v) => setState(() => _brandId = v), onCreate: _createBrand),
        const SizedBox(height: 12),
        _buildDropdownWithCreate(
          label: 'Categoria',
          value: _categoryId,
          options: _categories,
          onChanged: (v) => setState(() => _categoryId = v),
          onSuggest: _suggestCategory,
          suggesting: _aiSuggestingCategory,
        ),
        const SizedBox(height: 12),
        _buildDropdownWithCreate(
          label: 'Localização',
          value: _locationId,
          options: _locations,
          onChanged: (v) => setState(() => _locationId = v),
          onCreate: _createLocation,
          onSuggest: _suggestLocation,
          suggesting: _aiSuggestingLocation,
        ),
      ],
    );
  }

  Widget _buildStep2() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
      children: [
        const Text('FOTO DO PRODUTO', style: TextStyle(fontSize: 10, letterSpacing: 1.2, color: DomusColors.textSecondary)),
        const SizedBox(height: 8),
        Row(
          children: [
            Stack(
              children: [
                Container(
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(border: Border.all(color: DomusColors.amber), color: DomusColors.surface),
                  clipBehavior: Clip.antiAlias,
                  child: _pendingPhotoFile != null
                      ? Image.file(_pendingPhotoFile!, fit: BoxFit.cover)
                      : _pendingPhotoUrl != null
                          ? Image.network(_pendingPhotoUrl!, fit: BoxFit.cover)
                          : const Icon(Icons.inventory_2_outlined, color: DomusColors.textVeryMuted, size: 28),
                ),
                if (_pendingPhotoUrl != null && _pendingPhotoFile == null)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Container(
                      color: DomusColors.amber,
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      alignment: Alignment.center,
                      child: const Text('OFF', style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: DomusColors.background, letterSpacing: .5)),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 10),
            InkWell(
              onTap: _pickPhoto,
              child: Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(border: Border.all(color: DomusColors.borderStrong, style: BorderStyle.solid)),
                alignment: Alignment.center,
                child: const Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add_a_photo_outlined, color: DomusColors.textSecondary, size: 20),
                    SizedBox(height: 6),
                    Text('Tirar foto', style: TextStyle(color: DomusColors.textSecondary, fontSize: 12)),
                  ],
                ),
              ),
            ),
            if (_pendingPhotoFile != null || _pendingPhotoUrl != null) ...[
              const SizedBox(width: 10),
              IconButton(onPressed: _removePhoto, icon: const Icon(Icons.delete_outline, color: DomusColors.error, size: 20)),
            ],
          ],
        ),

        const SizedBox(height: 24),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('TAGS', style: TextStyle(fontSize: 10, letterSpacing: 1.2, color: DomusColors.textSecondary)),
            if (_aiAvailable)
              TextButton.icon(
                onPressed: _aiSuggestingTags ? null : _suggestTags,
                icon: _aiSuggestingTags
                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.auto_awesome, size: 14, color: DomusColors.amber),
                label: const Text('Sugerir', style: TextStyle(fontSize: 12)),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _tags.map((tag) {
            final id = tag['id'] as String;
            final selected = _tagIds.contains(id);
            return GestureDetector(
              onTap: () => setState(() => selected ? _tagIds.remove(id) : _tagIds.add(id)),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                decoration: BoxDecoration(
                  border: Border.all(color: selected ? DomusColors.amber : DomusColors.border),
                  color: selected ? DomusColors.amberSubtle : Colors.transparent,
                ),
                child: Text(tag['name'] as String, style: TextStyle(fontSize: 13, color: selected ? DomusColors.amber : DomusColors.textSecondary)),
              ),
            );
          }).toList(),
        ),

        const SizedBox(height: 26),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('QTD. MÍNIMA', style: TextStyle(fontSize: 10, letterSpacing: 1.2, color: DomusColors.textSecondary)),
                  const SizedBox(height: 8),
                  Container(
                    height: 52,
                    decoration: BoxDecoration(border: Border.all(color: DomusColors.borderStrong), color: DomusColors.surface),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    alignment: Alignment.centerLeft,
                    child: TextField(
                      controller: _minQuantityCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: const TextStyle(fontSize: 16, color: Colors.white),
                      decoration: const InputDecoration(border: InputBorder.none, isCollapsed: true),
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
                    onTap: () async {
                      final picked = await showDatePicker(context: context, initialDate: _purchasedAt, firstDate: DateTime(2000), lastDate: DateTime(2100));
                      if (picked != null) setState(() => _purchasedAt = picked);
                    },
                    child: Container(
                      height: 52,
                      decoration: BoxDecoration(border: Border.all(color: DomusColors.border), color: DomusColors.surface),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      alignment: Alignment.centerLeft,
                      child: Text(_fmtDateBr(_purchasedAt), style: const TextStyle(fontSize: 15, color: DomusColors.textSecondary)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),

        const SizedBox(height: 24),
        const Text('NOTAS', style: TextStyle(fontSize: 10, letterSpacing: 1.2, color: DomusColors.textSecondary)),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(border: Border.all(color: DomusColors.border), color: DomusColors.surface),
          padding: const EdgeInsets.all(14),
          child: TextField(
            controller: _notesCtrl,
            maxLines: 3,
            style: const TextStyle(fontSize: 14, color: Colors.white),
            decoration: const InputDecoration(border: InputBorder.none, isCollapsed: true, hintText: 'Opcional'),
          ),
        ),
      ],
    );
  }

  String _unitLabelOf(String value) => _unitOptions.firstWhere((u) => u['value'] == value)['label']!;

  Widget _buildDropdownWithCreate({
    required String label,
    required String? value,
    required List<Map<String, dynamic>> options,
    required void Function(String?) onChanged,
    VoidCallback? onCreate,
    VoidCallback? onSuggest,
    bool suggesting = false,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Container(
            height: 52,
            decoration: BoxDecoration(border: Border.all(color: DomusColors.border), color: DomusColors.surface),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                isExpanded: true,
                value: options.any((o) => o['id'] == value) ? value : null,
                hint: Text(label, style: const TextStyle(color: DomusColors.textMuted, fontSize: 15)),
                dropdownColor: DomusColors.surface,
                icon: const Icon(Icons.expand_more_rounded, color: DomusColors.textMuted),
                items: options.map((o) => DropdownMenuItem(value: o['id'] as String, child: Text(o['name'] as String, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white)))).toList(),
                onChanged: onChanged,
              ),
            ),
          ),
        ),
        if (onCreate != null)
          IconButton(onPressed: onCreate, icon: const Icon(Icons.add_circle_outline, color: DomusColors.textSecondary, size: 20), tooltip: 'Criar $label'),
        if (_aiAvailable && onSuggest != null)
          IconButton(
            onPressed: suggesting ? null : onSuggest,
            icon: suggesting
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.auto_awesome, color: DomusColors.amber, size: 20),
            tooltip: 'Sugerir por IA',
          ),
      ],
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
