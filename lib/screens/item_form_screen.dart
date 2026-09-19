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
  const ItemFormResult({required this.outcome, required this.name, required this.quantity, required this.unit});
  final ItemFormOutcome outcome;
  final String name;
  final num quantity;
  final String unit;
}

/// Formulário nativo de item novo — equivalente a
/// `src/components/inventory/ItemModal.vue` quando aberto a partir do
/// scanner (`initialEan` sempre presente nesse caso, dispara a busca no
/// Open Food Facts sozinho, igual ao Vue).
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
  final _initialQuantityCtrl = TextEditingController(text: '0');

  String _unit = 'un';
  String? _brandId;
  String? _categoryId;
  String? _locationId;
  final Set<String> _tagIds = {};
  DateTime? _initialExpiration;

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
        .from('categories')
        .select('id, name, parent_id')
        .eq('type', 'estoque')
        .or('workspace_id.is.null,workspace_id.eq.${widget.workspaceId}');
    if (mounted) setState(() => _categories = List<Map<String, dynamic>>.from(data));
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
        title: Text(title),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Criar')),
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

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  num get _initialQuantity => num.tryParse(_initialQuantityCtrl.text.replaceAll(',', '.')) ?? 0;
  num get _minQuantity => num.tryParse(_minQuantityCtrl.text.replaceAll(',', '.')) ?? 0;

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
        'p_expiration_date': _initialExpiration == null
            ? null
            : '${_initialExpiration!.year.toString().padLeft(4, '0')}-${_initialExpiration!.month.toString().padLeft(2, '0')}-${_initialExpiration!.day.toString().padLeft(2, '0')}',
        'p_location_id': _locationId,
      }) as String;

      await SupabaseService.client.from('estoque_item_tags').delete().eq('item_id', itemId);
      if (_tagIds.isNotEmpty) {
        await SupabaseService.client
            .from('estoque_item_tags')
            .insert(_tagIds.map((id) => {'item_id': itemId, 'tag_id': id}).toList());
      }

      await _uploadPendingPhoto(itemId);

      if (_pendingOffNutritionUpdate != null) {
        await SupabaseService.client.from('estoque_items').update(_pendingOffNutritionUpdate!).eq('id', itemId);
      }

      if (!mounted) return;
      Navigator.of(context).pop(ItemFormResult(
        outcome: continueScanning ? ItemFormOutcome.savedContinue : ItemFormOutcome.saved,
        name: _nameCtrl.text.trim(),
        quantity: _initialQuantity,
        unit: _unit,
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
      appBar: AppBar(
        title: const Text('Novo Item'),
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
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
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 100),
                children: [
                  _buildPhotoPicker(),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(labelText: 'Nome *'),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _eanCtrl,
                          readOnly: true,
                          decoration: const InputDecoration(labelText: 'EAN'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (_searchingEan)
                        const Padding(
                          padding: EdgeInsets.all(12),
                          child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                        ),
                    ],
                  ),
                  if (_eanLookupMessage.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        _eanLookupMessage,
                        style: TextStyle(fontSize: 12, color: _eanFound ? DomusColors.success : DomusColors.textMuted),
                      ),
                    ),
                  const SizedBox(height: 16),
                  _buildDropdownWithCreate(
                    label: 'Marca',
                    value: _brandId,
                    options: _brands,
                    onChanged: (v) => setState(() => _brandId = v),
                    onCreate: _createBrand,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _unit,
                    decoration: const InputDecoration(labelText: 'Unidade'),
                    dropdownColor: DomusColors.surface,
                    items: _unitOptions
                        .map((u) => DropdownMenuItem(value: u['value'], child: Text(u['label']!)))
                        .toList(),
                    onChanged: (v) => setState(() => _unit = v ?? 'un'),
                  ),
                  const SizedBox(height: 12),
                  _buildDropdownRowWithAi(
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
                  const SizedBox(height: 16),
                  _buildTagsField(),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _minQuantityCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Quantidade mínima'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _notesCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: 'Notas'),
                  ),
                  const SizedBox(height: 20),
                  Text('Estoque inicial', style: Theme.of(context).textTheme.titleSmall?.copyWith(color: DomusColors.textSecondary)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _initialQuantityCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(labelText: 'Quantidade'),
                        ),
                      ),
                      const SizedBox(width: 12),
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
                          child: InputDecorator(
                            decoration: const InputDecoration(labelText: 'Validade'),
                            child: Text(
                              _initialExpiration == null
                                  ? 'Sem data'
                                  : '${_initialExpiration!.day.toString().padLeft(2, '0')}/${_initialExpiration!.month.toString().padLeft(2, '0')}/${_initialExpiration!.year}',
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
      bottomNavigationBar: _loadingLookup
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _saving ? null : () => _save(continueScanning: false),
                        child: const Text('Salvar'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        onPressed: _saving ? null : () => _save(continueScanning: true),
                        child: _saving
                            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Text('Salvar e escanear próximo'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildPhotoPicker() {
    Widget preview;
    if (_pendingPhotoFile != null) {
      preview = Image.file(_pendingPhotoFile!, fit: BoxFit.cover);
    } else if (_pendingPhotoUrl != null) {
      preview = Image.network(_pendingPhotoUrl!, fit: BoxFit.cover);
    } else {
      preview = const Icon(Icons.inventory_2_outlined, size: 36, color: DomusColors.textMuted);
    }
    return Row(
      children: [
        Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            color: DomusColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: DomusColors.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: preview,
        ),
        const SizedBox(width: 12),
        TextButton(onPressed: _pickPhoto, child: const Text('Trocar foto')),
        if (_pendingPhotoFile != null || _pendingPhotoUrl != null)
          TextButton(
            onPressed: _removePhoto,
            child: const Text('Remover', style: TextStyle(color: DomusColors.error)),
          ),
      ],
    );
  }

  Widget _buildDropdownWithCreate({
    required String label,
    required String? value,
    required List<Map<String, dynamic>> options,
    required void Function(String?) onChanged,
    required VoidCallback onCreate,
    VoidCallback? onSuggest,
    bool suggesting = false,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: DropdownButtonFormField<String>(
            initialValue: options.any((o) => o['id'] == value) ? value : null,
            decoration: InputDecoration(labelText: label),
            dropdownColor: DomusColors.surface,
            isExpanded: true,
            items: options
                .map((o) => DropdownMenuItem(value: o['id'] as String, child: Text(o['name'] as String, overflow: TextOverflow.ellipsis)))
                .toList(),
            onChanged: onChanged,
          ),
        ),
        IconButton(
          onPressed: onCreate,
          icon: const Icon(Icons.add_circle_outline, color: DomusColors.textSecondary),
          tooltip: 'Criar $label',
        ),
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

  Widget _buildDropdownRowWithAi({
    required String label,
    required String? value,
    required List<Map<String, dynamic>> options,
    required void Function(String?) onChanged,
    required VoidCallback onSuggest,
    required bool suggesting,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: DropdownButtonFormField<String>(
            initialValue: options.any((o) => o['id'] == value) ? value : null,
            decoration: InputDecoration(labelText: label),
            dropdownColor: DomusColors.surface,
            isExpanded: true,
            items: options
                .map((o) => DropdownMenuItem(value: o['id'] as String, child: Text(o['name'] as String, overflow: TextOverflow.ellipsis)))
                .toList(),
            onChanged: onChanged,
          ),
        ),
        if (_aiAvailable)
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

  Widget _buildTagsField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text('Tags', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: DomusColors.textSecondary)),
            const Spacer(),
            if (_aiAvailable)
              TextButton.icon(
                onPressed: _aiSuggestingTags ? null : _suggestTags,
                icon: _aiSuggestingTags
                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.auto_awesome, size: 16, color: DomusColors.amber),
                label: const Text('Sugerir'),
              ),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _tags.map((tag) {
            final id = tag['id'] as String;
            final selected = _tagIds.contains(id);
            return FilterChip(
              label: Text(tag['name'] as String),
              selected: selected,
              onSelected: (v) => setState(() => v ? _tagIds.add(id) : _tagIds.remove(id)),
              selectedColor: DomusColors.amberSubtle,
              backgroundColor: DomusColors.surface,
            );
          }).toList(),
        ),
      ],
    );
  }
}
