import 'package:flutter/material.dart';

import '../services/cato_service.dart';
import '../theme/domus_theme.dart';

/// O que a tela de histórico devolve pra quem a abriu (CatoPanel).
class CatoHistoryResult {
  const CatoHistoryResult({
    this.selectedId,
    this.newConversation = false,
    this.activeDeleted = false,
  });

  /// Conversa escolhida na lista.
  final String? selectedId;

  /// Usuário tocou em "Nova conversa".
  final bool newConversation;

  /// A conversa que estava aberta foi apagada (ou todas foram) — o painel
  /// precisa voltar pra uma conversa vazia.
  final bool activeDeleted;
}

/// Histórico de conversas do Cato: busca por título, agrupado por data,
/// apagar uma ou todas. Equivalente nativo da folha de histórico do Chat.vue.
class CatoHistoryScreen extends StatefulWidget {
  const CatoHistoryScreen({
    super.key,
    required this.workspaceId,
    required this.activeId,
  });

  final String workspaceId;
  final String? activeId;

  @override
  State<CatoHistoryScreen> createState() => _CatoHistoryScreenState();
}

class _CatoHistoryScreenState extends State<CatoHistoryScreen> {
  final _searchController = TextEditingController();

  List<CatoConversation> _conversations = const [];
  bool _loading = true;
  String? _error;
  String _query = '';
  bool _activeDeleted = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await CatoService.listConversations(widget.workspaceId);
      if (!mounted) return;
      setState(() {
        _conversations = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is CatoException
            ? e.message
            : 'Não foi possível carregar as conversas.';
        _loading = false;
      });
    }
  }

  void _close([CatoHistoryResult? result]) {
    Navigator.of(
      context,
    ).pop(result ?? CatoHistoryResult(activeDeleted: _activeDeleted));
  }

  Future<bool> _confirm({
    required String title,
    required String message,
    required String action,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: DomusColors.surface,
        title: Text(title, style: const TextStyle(fontSize: 17)),
        content: Text(
          message,
          style: const TextStyle(color: DomusColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              action,
              style: const TextStyle(color: DomusColors.error),
            ),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _delete(CatoConversation conv) async {
    final ok = await _confirm(
      title: 'Apagar conversa?',
      message:
          '"${conv.title ?? 'Nova conversa'}" e os anexos dela serão apagados. Não dá pra desfazer.',
      action: 'Apagar',
    );
    if (!ok || !mounted) return;
    try {
      await CatoService.deleteConversation(conv.id);
      if (!mounted) return;
      setState(() {
        _conversations = _conversations.where((c) => c.id != conv.id).toList();
        if (conv.id == widget.activeId) _activeDeleted = true;
      });
    } catch (e) {
      _showError(e);
    }
  }

  Future<void> _deleteAll() async {
    final ok = await _confirm(
      title: 'Apagar todas as conversas?',
      message:
          'Todas as conversas do Cato dessa casa e os anexos delas serão apagados. Não dá pra desfazer.',
      action: 'Apagar tudo',
    );
    if (!ok || !mounted) return;
    try {
      await CatoService.deleteAllConversations(widget.workspaceId);
      if (!mounted) return;
      setState(() {
        _conversations = const [];
        _activeDeleted = true;
      });
    } catch (e) {
      _showError(e);
    }
  }

  void _showError(Object e) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          e is CatoException ? e.message : 'Não foi possível concluir.',
        ),
      ),
    );
  }

  List<CatoConversation> get _filtered {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return _conversations;
    return _conversations
        .where((c) => (c.title ?? 'nova conversa').toLowerCase().contains(q))
        .toList();
  }

  /// Agrupa por dia mantendo a ordem (já vem da mais recente pra mais antiga).
  List<MapEntry<String, List<CatoConversation>>> get _groups {
    final groups = <String, List<CatoConversation>>{};
    for (final c in _filtered) {
      groups.putIfAbsent(_dateGroupLabel(c.updatedAt), () => []).add(c);
    }
    return groups.entries.toList();
  }

  @override
  Widget build(BuildContext context) {
    final groups = _groups;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Scaffold(
        backgroundColor: DomusColors.background,
        appBar: AppBar(
          backgroundColor: DomusColors.background,
          leading: IconButton(
            tooltip: 'Voltar',
            icon: const Icon(Icons.arrow_back),
            onPressed: _close,
          ),
          title: const Text('Conversas'),
          actions: [
            IconButton(
              tooltip: 'Nova conversa',
              icon: const Icon(Icons.add_comment_outlined),
              onPressed: () =>
                  _close(const CatoHistoryResult(newConversation: true)),
            ),
            if (_conversations.isNotEmpty)
              IconButton(
                tooltip: 'Apagar todas',
                icon: const Icon(Icons.delete_sweep_outlined),
                onPressed: _deleteAll,
              ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
              child: TextField(
                controller: _searchController,
                onChanged: (v) => setState(() => _query = v),
                style: const TextStyle(color: DomusColors.textPrimary),
                decoration: InputDecoration(
                  hintText: 'Buscar nas conversas',
                  hintStyle: const TextStyle(color: DomusColors.textMuted),
                  prefixIcon: const Icon(
                    Icons.search,
                    color: DomusColors.textMuted,
                  ),
                  filled: true,
                  fillColor: DomusColors.surface,
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: DomusColors.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: DomusColors.border),
                  ),
                ),
              ),
            ),
            Expanded(child: _buildBody(groups)),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(List<MapEntry<String, List<CatoConversation>>> groups) {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: DomusColors.amber),
      );
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: DomusColors.textSecondary),
              ),
              const SizedBox(height: 12),
              TextButton(onPressed: _load, child: const Text('Tentar de novo')),
            ],
          ),
        ),
      );
    }
    if (groups.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            _conversations.isEmpty
                ? 'Suas conversas com o Cato aparecem aqui.'
                : 'Nenhuma conversa encontrada.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: DomusColors.textMuted),
          ),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        for (final group in groups) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 6),
            child: Text(
              group.key.toUpperCase(),
              style: const TextStyle(
                color: DomusColors.textVeryMuted,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
              ),
            ),
          ),
          for (final conv in group.value)
            _ConversationTile(
              conversation: conv,
              active: conv.id == widget.activeId && !_activeDeleted,
              onTap: () => _close(CatoHistoryResult(selectedId: conv.id)),
              onDelete: () => _delete(conv),
            ),
        ],
      ],
    );
  }
}

class _ConversationTile extends StatelessWidget {
  const _ConversationTile({
    required this.conversation,
    required this.active,
    required this.onTap,
    required this.onDelete,
  });

  final CatoConversation conversation;
  final bool active;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.only(left: 18, right: 4),
        child: SizedBox(
          height: 52,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  conversation.title ?? 'Nova conversa',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    color: active ? DomusColors.amber : DomusColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                _relativeDate(conversation.updatedAt),
                style: const TextStyle(
                  color: DomusColors.textMuted,
                  fontSize: 12,
                ),
              ),
              IconButton(
                tooltip: 'Apagar conversa',
                icon: const Icon(
                  Icons.delete_outline,
                  size: 20,
                  color: DomusColors.textVeryMuted,
                ),
                onPressed: onDelete,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

const _months = [
  'janeiro',
  'fevereiro',
  'março',
  'abril',
  'maio',
  'junho',
  'julho',
  'agosto',
  'setembro',
  'outubro',
  'novembro',
  'dezembro',
];

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

String _two(int n) => n.toString().padLeft(2, '0');

String _dateGroupLabel(DateTime date) {
  final now = DateTime.now();
  if (_sameDay(date, now)) return 'Hoje';
  if (_sameDay(date, now.subtract(const Duration(days: 1)))) return 'Ontem';
  return '${date.day} de ${_months[date.month - 1]}';
}

String _relativeDate(DateTime date) {
  final now = DateTime.now();
  if (_sameDay(date, now)) return '${_two(date.hour)}:${_two(date.minute)}';
  if (_sameDay(date, now.subtract(const Duration(days: 1)))) return 'Ontem';
  return '${_two(date.day)}/${_two(date.month)}';
}
