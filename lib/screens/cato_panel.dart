import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/cato_service.dart';
import '../theme/domus_theme.dart';

/// Tela nativa do Cato — mesma conversa que o web (Chat.vue) e o Telegram
/// usam (chat_conversations/chat_messages, function 'chat' compartilhada).
/// Ocupa o lugar da WebView quando a aba Cato está selecionada (ver
/// shell_screen.dart) — a pílula flutuante continua por cima, por isso o
/// [bottomReserve] no fim da coluna.
class CatoPanel extends StatefulWidget {
  const CatoPanel({super.key, required this.workspaceId});

  final String? workspaceId;

  @override
  State<CatoPanel> createState() => _CatoPanelState();
}

class _CatoPanelState extends State<CatoPanel> {
  final List<CatoMessage> _messages = [];
  final _scrollController = ScrollController();
  final _inputController = TextEditingController();
  final _focusNode = FocusNode();

  String? _conversationId;
  bool _loadingHistory = true;
  bool _sending = false;
  String? _errorBanner;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _inputController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    final workspaceId = widget.workspaceId;
    if (workspaceId == null) {
      setState(() => _loadingHistory = false);
      return;
    }
    final convId = await CatoService.latestConversationId(workspaceId);
    if (convId != null) {
      final history = await CatoService.getHistory(
        workspaceId: workspaceId,
        conversationId: convId,
      );
      if (!mounted) return;
      setState(() {
        _conversationId = convId;
        _messages.addAll(history);
        _loadingHistory = false;
      });
      _scrollToBottomSoon();
    } else {
      if (!mounted) return;
      setState(() => _loadingHistory = false);
    }
  }

  void _scrollToBottomSoon() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _send() async {
    final workspaceId = widget.workspaceId;
    final text = _inputController.text.trim();
    if (text.isEmpty || workspaceId == null || _sending) return;

    _inputController.clear();
    setState(() {
      _errorBanner = null;
      _messages.add(
        CatoMessage(
          id: 'local-${DateTime.now().microsecondsSinceEpoch}',
          content: text,
          isUser: true,
        ),
      );
      _sending = true;
    });
    _scrollToBottomSoon();

    try {
      final result = await CatoService.sendMessage(
        workspaceId: workspaceId,
        conversationId: _conversationId,
        message: text,
      );
      if (!mounted) return;
      setState(() {
        _conversationId = result.conversationId;
        _messages.add(
          CatoMessage(
            id: 'local-${DateTime.now().microsecondsSinceEpoch}-r',
            content: result.response,
            isUser: false,
            pendingAction: result.pendingAction,
          ),
        );
      });
      _scrollToBottomSoon();
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _errorBanner = e is CatoException
            ? e.message
            : 'Erro ao falar com o Cato.',
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _confirmAction(CatoMessage message) async {
    final workspaceId = widget.workspaceId;
    final pending = message.pendingAction;
    final convId = _conversationId;
    if (workspaceId == null || pending == null || convId == null) return;

    setState(() => _sending = true);
    try {
      final resultText = await CatoService.confirmAction(
        workspaceId: workspaceId,
        conversationId: convId,
        pendingAction: pending,
      );
      if (!mounted) return;
      setState(() {
        message.pendingAction = null;
        _messages.add(
          CatoMessage(
            id: 'local-${DateTime.now().microsecondsSinceEpoch}-c',
            content: resultText,
            isUser: false,
          ),
        );
      });
      _scrollToBottomSoon();
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _errorBanner = e is CatoException
            ? e.message
            : 'Erro ao confirmar.',
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _cancelAction(CatoMessage message) {
    setState(() => message.pendingAction = null);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.workspaceId == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text(
            'Carregando o espaço...',
            style: TextStyle(color: DomusColors.textSecondary),
          ),
        ),
      );
    }

    return Column(
      children: [
        Expanded(
          child: _loadingHistory
              ? const Center(
                  child: CircularProgressIndicator(color: DomusColors.amber),
                )
              : _messages.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Text(
                      'Pergunta o que quiser sobre a casa — gastos, orçamento, estoque. Posso criar lançamentos, categorias e mais, sempre te mostrando antes de salvar.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: DomusColors.textSecondary,
                        height: 1.4,
                      ),
                    ),
                  ),
                )
              : ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.fromLTRB(14, 16, 14, 12),
                  itemCount: _messages.length,
                  itemBuilder: (context, i) => _MessageBubble(
                    message: _messages[i],
                    busy: _sending,
                    onConfirm: () => _confirmAction(_messages[i]),
                    onCancel: () => _cancelAction(_messages[i]),
                  ),
                ),
        ),
        if (_errorBanner != null)
          Container(
            margin: const EdgeInsets.fromLTRB(14, 0, 14, 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: DomusColors.errorSubtle,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              _errorBanner!,
              style: const TextStyle(color: DomusColors.error, fontSize: 13),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Container(
                  constraints: const BoxConstraints(maxHeight: 120),
                  decoration: BoxDecoration(
                    color: DomusColors.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: DomusColors.border),
                  ),
                  child: TextField(
                    controller: _inputController,
                    focusNode: _focusNode,
                    minLines: 1,
                    maxLines: 5,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    style: const TextStyle(
                      color: DomusColors.textPrimary,
                      fontSize: 14.5,
                    ),
                    decoration: const InputDecoration(
                      hintText: 'Pergunte ao Cato...',
                      hintStyle: TextStyle(color: DomusColors.textMuted),
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: _sending ? null : _send,
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: _sending ? DomusColors.border : DomusColors.amber,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: _sending
                      ? const Padding(
                          padding: EdgeInsets.all(12),
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: DomusColors.textMuted,
                          ),
                        )
                      : const Icon(
                          Icons.arrow_upward_rounded,
                          color: DomusColors.background,
                        ),
                ),
              ),
            ],
          ),
        ),
        // Reserva o espaço da pílula flutuante (ver shell_screen.dart) —
        // sem isso o campo de texto fica embaixo dela.
        const SizedBox(height: 86),
      ],
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    required this.message,
    required this.busy,
    required this.onConfirm,
    required this.onCancel,
  });

  final CatoMessage message;
  final bool busy;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final isUser = message.isUser;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        mainAxisAlignment: isUser
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        children: [
          Flexible(
            child: Column(
              crossAxisAlignment: isUser
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: isUser
                        ? DomusColors.amberSubtle
                        : DomusColors.surface,
                    borderRadius: BorderRadius.only(
                      topLeft: const Radius.circular(16),
                      topRight: const Radius.circular(16),
                      bottomLeft: Radius.circular(isUser ? 16 : 4),
                      bottomRight: Radius.circular(isUser ? 4 : 16),
                    ),
                  ),
                  child: _MarkdownLiteText(
                    text: message.content,
                    color: isUser ? DomusColors.amber : DomusColors.textPrimary,
                  ),
                ),
                if (message.pendingAction != null) ...[
                  const SizedBox(height: 8),
                  _PendingActionCard(
                    pending: message.pendingAction!,
                    busy: busy,
                    onConfirm: onConfirm,
                    onCancel: onCancel,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PendingActionCard extends StatelessWidget {
  const _PendingActionCard({
    required this.pending,
    required this.busy,
    required this.onConfirm,
    required this.onCancel,
  });

  final CatoPendingAction pending;
  final bool busy;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  Color _itemColor(String? tone) {
    switch (tone) {
      case 'positive':
        return DomusColors.success;
      case 'negative':
        return DomusColors.error;
      case 'warning':
        return DomusColors.amber;
      default:
        return DomusColors.textPrimary;
    }
  }

  @override
  Widget build(BuildContext context) {
    final card = pending.card;
    return Container(
      constraints: const BoxConstraints(maxWidth: 300),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: DomusColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: DomusColors.amberSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (card != null) ...[
            Text(
              card.title,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: DomusColors.textMuted,
                letterSpacing: 0.4,
              ),
            ),
            if (card.subtitle != null) ...[
              const SizedBox(height: 2),
              Text(
                card.subtitle!,
                style: const TextStyle(
                  fontSize: 11,
                  color: DomusColors.textVeryMuted,
                ),
              ),
            ],
            const SizedBox(height: 10),
            ...card.items.map(
              (item) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        item.label,
                        style: const TextStyle(
                          fontSize: 13,
                          color: DomusColors.textSecondary,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      item.value,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: _itemColor(item.color),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (card.footer != null) ...[
              const Divider(height: 18, color: DomusColors.border),
              Text(
                card.footer!,
                style: const TextStyle(
                  fontSize: 12,
                  color: DomusColors.textMuted,
                ),
              ),
            ],
          ] else
            Text(
              pending.summary,
              style: const TextStyle(
                fontSize: 13,
                color: DomusColors.textPrimary,
              ),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: busy ? null : onCancel,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(38),
                    side: const BorderSide(color: DomusColors.border),
                    foregroundColor: DomusColors.textSecondary,
                  ),
                  child: const Text('Cancelar'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: busy ? null : onConfirm,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(38),
                  ),
                  child: busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: DomusColors.background,
                          ),
                        )
                      : const Text('Confirmar'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Markdown reduzido do Cato (**negrito**, "- " listas, [texto](url)) —
/// mesmo subconjunto que o formatCatoReplyForTelegram entende
/// (supabase/functions/telegram-webhook/index.ts). Sem pacote de markdown
/// de propósito: é só isso que o prompt do Cato produz.
class _MarkdownLiteText extends StatefulWidget {
  const _MarkdownLiteText({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  State<_MarkdownLiteText> createState() => _MarkdownLiteTextState();
}

class _MarkdownLiteTextState extends State<_MarkdownLiteText> {
  final List<TapGestureRecognizer> _recognizers = [];

  @override
  void dispose() {
    for (final r in _recognizers) {
      r.dispose();
    }
    super.dispose();
  }

  static final _boldRegex = RegExp(r'\*\*(.+?)\*\*');
  static final _linkRegex = RegExp(r'\[([^\]]+)\]\((https?://[^\s)]+)\)');

  List<InlineSpan> _parseLine(String line, TextStyle base) {
    final spans = <InlineSpan>[];
    final isBullet = line.trimLeft().startsWith('- ');
    final content = isBullet ? '•${line.trimLeft().substring(1)}' : line;

    // Primeiro separa por link (prioridade), depois por negrito dentro de
    // cada pedaço — markdown aninhado de verdade não existe no prompt do
    // Cato, não precisa de parser recursivo.
    var lastEnd = 0;
    for (final m in _linkRegex.allMatches(content)) {
      if (m.start > lastEnd) {
        spans.addAll(_parseBold(content.substring(lastEnd, m.start), base));
      }
      final recognizer = TapGestureRecognizer()
        ..onTap = () => launchUrl(
          Uri.parse(m.group(2)!),
          mode: LaunchMode.externalApplication,
        );
      _recognizers.add(recognizer);
      spans.add(
        TextSpan(
          text: m.group(1),
          style: base.copyWith(
            decoration: TextDecoration.underline,
            fontWeight: FontWeight.w600,
          ),
          recognizer: recognizer,
        ),
      );
      lastEnd = m.end;
    }
    if (lastEnd < content.length) {
      spans.addAll(_parseBold(content.substring(lastEnd), base));
    }
    return spans;
  }

  List<InlineSpan> _parseBold(String text, TextStyle base) {
    final spans = <InlineSpan>[];
    var lastEnd = 0;
    for (final m in _boldRegex.allMatches(text)) {
      if (m.start > lastEnd) {
        spans.add(
          TextSpan(text: text.substring(lastEnd, m.start), style: base),
        );
      }
      spans.add(
        TextSpan(
          text: m.group(1),
          style: base.copyWith(fontWeight: FontWeight.w700),
        ),
      );
      lastEnd = m.end;
    }
    if (lastEnd < text.length) {
      spans.add(TextSpan(text: text.substring(lastEnd), style: base));
    }
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();

    final base = TextStyle(color: widget.color, fontSize: 14.5, height: 1.35);
    final lines = widget.text.split('\n');
    return RichText(
      text: TextSpan(
        children: [
          for (var i = 0; i < lines.length; i++) ...[
            if (i > 0) const TextSpan(text: '\n'),
            ..._parseLine(lines[i], base),
          ],
        ],
      ),
    );
  }
}
