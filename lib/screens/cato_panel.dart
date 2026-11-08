import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/cato_service.dart';
import '../theme/domus_theme.dart';
import 'cato_history_screen.dart';

/// Tela nativa do Cato — mesma conversa que o web (Chat.vue) e o Telegram
/// usam (chat_conversations/chat_messages, function 'chat' compartilhada).
/// Ocupa o lugar da WebView quando a aba Cato está selecionada (ver
/// shell_screen.dart) — a pílula flutuante continua por cima, por isso o
/// [bottomReserve] no fim da coluna.
class CatoPanel extends StatefulWidget {
  const CatoPanel({
    super.key,
    required this.workspaceId,
    this.onOpenAiSettings,
    this.onOpenPath,
  });

  final String? workspaceId;

  /// Leva pra Configurações → Chave de IA (tela sem IA configurada).
  final VoidCallback? onOpenAiSettings;

  /// Abre uma rota web no shell (ex.: receita tocada num card do Cato).
  final void Function(String path)? onOpenPath;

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

  /// A casa tem IA configurada? `null` = ainda checando; falha de rede também
  /// fica `null` e não bloqueia o chat (o erro aparece ao enviar).
  bool? _hasAi;

  /// Imagem escolhida e ainda não enviada (sobe junto com a próxima mensagem).
  XFile? _pending;

  static const _suggestions = [
    'Quanto eu gastei com alimentação este mês?',
    'Como estão meus orçamentos esse mês?',
    'Qual a fatura total dos meus cartões de crédito?',
    'Resuma o saldo das minhas contas',
  ];

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  @override
  void didUpdateWidget(CatoPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Trocou de casa: as conversas são por casa, recomeça do zero.
    if (oldWidget.workspaceId != widget.workspaceId) {
      _messages.clear();
      _conversationId = null;
      _errorBanner = null;
      _hasAi = null;
      _loadingHistory = true;
      _bootstrap();
    }
  }

  Future<void> _bootstrap() async {
    final workspaceId = widget.workspaceId;
    if (workspaceId == null) {
      if (mounted) setState(() => _loadingHistory = false);
      return;
    }
    final hasAi = await CatoService.hasAiProvider(workspaceId);
    if (!mounted || workspaceId != widget.workspaceId) return;
    setState(() => _hasAi = hasAi);
    if (hasAi == false) {
      setState(() => _loadingHistory = false);
      return;
    }
    await _loadHistory();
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
      await _openConversation(convId);
    } else {
      if (!mounted) return;
      setState(() => _loadingHistory = false);
    }
  }

  /// Carrega uma conversa existente no painel (a mais recente ao abrir, ou a
  /// escolhida no histórico).
  Future<void> _openConversation(String conversationId) async {
    final workspaceId = widget.workspaceId;
    if (workspaceId == null) return;
    setState(() {
      _loadingHistory = true;
      _errorBanner = null;
    });
    final history = await CatoService.getHistory(
      workspaceId: workspaceId,
      conversationId: conversationId,
    );
    if (!mounted || workspaceId != widget.workspaceId) return;
    setState(() {
      _conversationId = conversationId;
      _messages
        ..clear()
        ..addAll(history);
      _loadingHistory = false;
    });
    _scrollToBottomSoon();
  }

  void _startNewConversation() {
    if (_sending) return;
    setState(() {
      _conversationId = null;
      _messages.clear();
      _errorBanner = null;
      _inputController.clear();
    });
  }

  Future<void> _openHistory() async {
    final workspaceId = widget.workspaceId;
    if (workspaceId == null || _sending) return;
    final result = await Navigator.of(context).push<CatoHistoryResult>(
      MaterialPageRoute(
        builder: (_) => CatoHistoryScreen(
          workspaceId: workspaceId,
          activeId: _conversationId,
        ),
      ),
    );
    if (!mounted || result == null) return;
    if (result.selectedId != null) {
      if (result.selectedId != _conversationId) {
        await _openConversation(result.selectedId!);
      }
    } else if (result.newConversation || result.activeDeleted) {
      _startNewConversation();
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

  Future<void> _pickAttachment() async {
    if (_sending) return;
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: DomusColors.surface,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Tirar foto'),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Escolher da galeria'),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;
    try {
      final picked = await ImagePicker().pickImage(
        source: source,
        imageQuality: 85,
      );
      if (picked == null || !mounted) return;
      final ext = picked.name.split('.').last.toLowerCase();
      if (!CatoService.imageExtensions.contains(ext)) {
        setState(
          () => _errorBanner = 'Formato não suportado. Use JPG, PNG ou WEBP.',
        );
        return;
      }
      if (await picked.length() > CatoService.maxAttachmentBytes) {
        if (!mounted) return;
        setState(() => _errorBanner = 'Arquivo muito grande (máx. 10MB).');
        return;
      }
      if (!mounted) return;
      setState(() {
        _pending = picked;
        _errorBanner = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorBanner = 'Não foi possível abrir a imagem.');
    }
  }

  List<CatoCommand>? _commands;

  /// Folha com os comandos fixos (mesmos do Telegram, sem IA). Sem argumento
  /// roda na hora; com argumento preenche o campo pra completar.
  Future<void> _openCommands() async {
    final workspaceId = widget.workspaceId;
    if (workspaceId == null || _sending) return;
    try {
      _commands ??= await CatoService.listCommands(workspaceId);
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _errorBanner = e is CatoException
            ? e.message
            : 'Não foi possível carregar os comandos.',
      );
      return;
    }
    if (!mounted) return;
    final picked = await showModalBottomSheet<CatoCommand>(
      context: context,
      isScrollControlled: true,
      backgroundColor: DomusColors.surface,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.75,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: 12),
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 4),
                child: Text(
                  'Comandos',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  'Os mesmos do Telegram. Respondem na hora, sem usar IA.',
                  style: TextStyle(
                    color: DomusColors.textMuted,
                    fontSize: 12.5,
                  ),
                ),
              ),
              for (final info in _commands!)
                ListTile(
                  leading: Text(
                    info.emoji,
                    style: const TextStyle(fontSize: 22),
                  ),
                  title: Text(
                    '/${info.command}${info.usage != null ? ' ${info.usage}' : ''}',
                    style: const TextStyle(fontSize: 14.5),
                  ),
                  subtitle: Text(
                    info.description,
                    style: const TextStyle(
                      color: DomusColors.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                  onTap: () => Navigator.pop(ctx, info),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    final text = '/${picked.command}';
    if (picked.usage != null) {
      _inputController.text = '$text ';
      _inputController.selection = TextSelection.collapsed(
        offset: _inputController.text.length,
      );
      _focusNode.requestFocus();
    } else {
      await _send(text);
    }
  }

  Future<void> _send([String? preset]) async {
    final workspaceId = widget.workspaceId;
    final text = (preset ?? _inputController.text).trim();
    final pending = _pending;
    if ((text.isEmpty && pending == null) || workspaceId == null || _sending) {
      return;
    }

    final typed = preset == null ? _inputController.text : null;
    var messageAdded = false;
    if (preset == null) _inputController.clear();
    setState(() {
      _errorBanner = null;
      _sending = true;
    });

    try {
      // Sobe o anexo antes: se falhar, nada foi enviado e o usuário pode
      // tentar de novo (a imagem e o texto continuam no campo).
      String? attachmentPath;
      if (pending != null) {
        attachmentPath = await CatoService.uploadAttachment(
          workspaceId: workspaceId,
          file: File(pending.path),
          name: pending.name,
        );
      }
      if (!mounted) return;
      messageAdded = true;
      setState(() {
        _pending = null;
        _messages.add(
          CatoMessage(
            id: 'local-${DateTime.now().microsecondsSinceEpoch}',
            content: text,
            isUser: true,
            attachmentUrl: attachmentPath,
            attachmentName: pending?.name,
            localAttachmentPath: pending?.path,
          ),
        );
      });
      _scrollToBottomSoon();

      final result = await CatoService.sendMessage(
        workspaceId: workspaceId,
        conversationId: _conversationId,
        message: text,
        attachmentUrl: attachmentPath,
        attachmentName: pending?.name,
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
            recipes: result.recipes,
          ),
        );
      });
      _scrollToBottomSoon();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorBanner = e is CatoException
            ? e.message
            : 'Erro ao falar com o Cato.';
        // Falhou antes de a mensagem entrar na conversa: devolve o texto.
        if (typed != null && !messageAdded) _inputController.text = typed;
      });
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

    if (_hasAi == false) {
      return _NoAiView(onConfigure: widget.onOpenAiSettings);
    }

    return Column(
      children: [
        _TopBar(
          onHistory: _openHistory,
          onNew: _messages.isEmpty ? null : _startNewConversation,
        ),
        Expanded(
          child: _loadingHistory
              ? const Center(
                  child: CircularProgressIndicator(color: DomusColors.amber),
                )
              : _messages.isEmpty && !_sending
              ? _EmptyState(suggestions: _suggestions, onPick: _send)
              : ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                  itemCount: _messages.length + (_sending ? 1 : 0),
                  itemBuilder: (context, i) {
                    if (i == _messages.length) return const _TypingBubble();
                    return _MessageBubble(
                      message: _messages[i],
                      busy: _sending,
                      onConfirm: () => _confirmAction(_messages[i]),
                      onCancel: () => _cancelAction(_messages[i]),
                      onOpenPath: widget.onOpenPath,
                    );
                  },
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
        if (_pending != null)
          _PendingAttachmentChip(
            file: _pending!,
            onRemove: _sending ? null : () => setState(() => _pending = null),
          ),
        // Campo em pílula única: comandos e anexo dentro, à esquerda; enviar à
        // direita (mesmo desenho do campo do web).
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          child: Container(
            constraints: const BoxConstraints(maxHeight: 140),
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
            decoration: BoxDecoration(
              color: DomusColors.surface,
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: DomusColors.border),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _FieldIconButton(
                  tooltip: 'Comandos',
                  onTap: _sending ? null : _openCommands,
                  child: const Text(
                    '/',
                    style: TextStyle(
                      color: DomusColors.textSecondary,
                      fontSize: 22,
                      fontWeight: FontWeight.w500,
                      height: 1,
                    ),
                  ),
                ),
                _FieldIconButton(
                  tooltip: 'Anexar imagem',
                  onTap: _sending ? null : _pickAttachment,
                  child: const Icon(
                    Icons.attach_file,
                    size: 22,
                    color: DomusColors.textSecondary,
                  ),
                ),
                Expanded(
                  child: TextField(
                    controller: _inputController,
                    focusNode: _focusNode,
                    minLines: 1,
                    maxLines: 5,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    // Altura de linha fixa (14.5 * 1.3 ≈ 18.9) + padding vertical
                    // 10.5 = 40dp numa linha: mesma altura dos botões da pílula,
                    // então texto e ícones ficam centralizados entre si.
                    style: const TextStyle(
                      color: DomusColors.textPrimary,
                      fontSize: 14.5,
                      height: 1.3,
                    ),
                    strutStyle: const StrutStyle(
                      fontSize: 14.5,
                      height: 1.3,
                      forceStrutHeight: true,
                    ),
                    // O tema do app define enabledBorder/focusedBorder, que valem
                    // mais que `border` — sem zerar todos, o campo desenha uma
                    // segunda caixa dentro da pílula.
                    decoration: const InputDecoration(
                      hintText: 'Pergunte ao Cato...',
                      hintStyle: TextStyle(
                        color: DomusColors.textMuted,
                        fontSize: 14.5,
                        height: 1.3,
                      ),
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      disabledBorder: InputBorder.none,
                      errorBorder: InputBorder.none,
                      focusedErrorBorder: InputBorder.none,
                      isCollapsed: true,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 10.5,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                GestureDetector(
                  onTap: _sending ? null : _send,
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: _sending ? DomusColors.border : DomusColors.amber,
                      shape: BoxShape.circle,
                    ),
                    child: _sending
                        ? const Padding(
                            padding: EdgeInsets.all(11),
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
        ),
        // Reserva o espaço da pílula flutuante (ver shell_screen.dart) —
        // sem isso o campo de texto fica embaixo dela.
        const SizedBox(height: 86),
      ],
    );
  }
}

/// Botão de ícone embutido na pílula do campo de texto (40x40, sem fundo).
class _FieldIconButton extends StatelessWidget {
  const _FieldIconButton({
    required this.tooltip,
    required this.onTap,
    required this.child,
  });

  final String tooltip;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        onTap: onTap,
        radius: 22,
        child: Opacity(
          opacity: onTap == null ? 0.4 : 1,
          child: SizedBox(width: 40, height: 40, child: Center(child: child)),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.onHistory, required this.onNew});

  final VoidCallback onHistory;
  final VoidCallback? onNew;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 2, 6, 0),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Histórico',
            icon: const Icon(Icons.history, color: DomusColors.textSecondary),
            onPressed: onHistory,
          ),
          const Spacer(),
          IconButton(
            tooltip: 'Nova conversa',
            icon: Icon(
              Icons.add_comment_outlined,
              color: onNew == null
                  ? DomusColors.textVeryMuted
                  : DomusColors.textSecondary,
            ),
            onPressed: onNew,
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.suggestions, required this.onPick});

  final List<String> suggestions;
  final void Function(String) onPick;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          const Text(
            'Como posso ajudar?',
            style: TextStyle(
              color: DomusColors.textPrimary,
              fontSize: 22,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Pergunte sobre gastos, orçamento e estoque. Posso criar lançamentos, categorias e mais, sempre te mostrando antes de salvar.',
            style: TextStyle(color: DomusColors.textSecondary, height: 1.4),
          ),
          const SizedBox(height: 18),
          for (final text in suggestions)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => onPick(text),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: DomusColors.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: DomusColors.border),
                  ),
                  child: Text(
                    text,
                    style: const TextStyle(
                      color: DomusColors.textPrimary,
                      fontSize: 14,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TypingBubble extends StatefulWidget {
  const _TypingBubble();

  @override
  State<_TypingBubble> createState() => _TypingBubbleState();
}

class _TypingBubbleState extends State<_TypingBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: const BoxDecoration(
          color: DomusColors.surface,
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(16),
            topRight: Radius.circular(16),
            bottomLeft: Radius.circular(4),
            bottomRight: Radius.circular(16),
          ),
        ),
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, child) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < 3; i++)
                Container(
                  width: 7,
                  height: 7,
                  margin: EdgeInsets.only(right: i == 2 ? 0 : 5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: DomusColors.textMuted.withValues(
                      alpha: 0.35 + 0.65 * _pulse(i),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Cada bolinha acende com um atraso de 1/3 do ciclo.
  double _pulse(int index) {
    final t = (_controller.value - index / 3) % 1.0;
    return t < 0.5 ? t * 2 : (1 - t) * 2;
  }
}

class _NoAiView extends StatelessWidget {
  const _NoAiView({required this.onConfigure});

  final VoidCallback? onConfigure;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: const BoxDecoration(
                color: DomusColors.amberSubtle,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.lock_outline, color: DomusColors.amber),
            ),
            const SizedBox(height: 16),
            const Text(
              'Cato precisa de uma chave de IA',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: DomusColors.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Configure sua chave da OpenRouter pra conversar com o Cato, receber sugestões automáticas e insights.',
              textAlign: TextAlign.center,
              style: TextStyle(color: DomusColors.textSecondary, height: 1.4),
            ),
            if (onConfigure != null) ...[
              const SizedBox(height: 18),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: DomusColors.amber,
                  foregroundColor: DomusColors.background,
                ),
                onPressed: onConfigure,
                child: const Text('Configurar chave de IA'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Miniatura do que está pra ser enviado, com botão de remover.
class _PendingAttachmentChip extends StatelessWidget {
  const _PendingAttachmentChip({required this.file, required this.onRemove});

  final XFile file;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.fromLTRB(14, 0, 14, 8),
        padding: const EdgeInsets.fromLTRB(8, 8, 4, 8),
        decoration: BoxDecoration(
          color: DomusColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: DomusColors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.file(
                File(file.path),
                width: 40,
                height: 40,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stack) => const SizedBox(
                  width: 40,
                  height: 40,
                  child: Icon(Icons.image_outlined),
                ),
              ),
            ),
            const SizedBox(width: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 180),
              child: Text(
                file.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: DomusColors.textSecondary,
                  fontSize: 12,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Remover anexo',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.close, size: 18),
              color: DomusColors.textMuted,
              onPressed: onRemove,
            ),
          ],
        ),
      ),
    );
  }
}

/// Anexo dentro da bolha: arquivo local na hora do envio; no histórico,
/// resolve a URL assinada do bucket privado sob demanda (como o web).
class _AttachmentView extends StatefulWidget {
  const _AttachmentView({required this.message});

  final CatoMessage message;

  @override
  State<_AttachmentView> createState() => _AttachmentViewState();
}

class _AttachmentViewState extends State<_AttachmentView> {
  String? _signedUrl;

  bool get _isImage =>
      RegExp(r'\.(png|jpe?g|gif|webp)$', caseSensitive: false).hasMatch(
        widget.message.attachmentName ?? widget.message.attachmentUrl ?? '',
      );

  @override
  void initState() {
    super.initState();
    final path = widget.message.attachmentUrl;
    if (widget.message.localAttachmentPath == null && path != null) {
      CatoService.signedAttachmentUrl(path).then((url) {
        if (mounted) setState(() => _signedUrl = url);
      });
    }
  }

  Future<void> _open() async {
    final url = _signedUrl;
    if (url != null) {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final local = widget.message.localAttachmentPath;
    final name = widget.message.attachmentName ?? 'Anexo';

    Widget? image;
    if (local != null) {
      image = Image.file(File(local), fit: BoxFit.cover);
    } else if (_isImage && _signedUrl != null) {
      image = Image.network(_signedUrl!, fit: BoxFit.cover);
    }

    if (image != null) {
      return GestureDetector(
        onTap: local == null ? _open : null,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(width: 200, height: 200, child: image),
        ),
      );
    }
    return GestureDetector(
      onTap: _open,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 220),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: DomusColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: DomusColors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.insert_drive_file_outlined,
              size: 20,
              color: DomusColors.amber,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: DomusColors.textSecondary,
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({
    required this.message,
    required this.busy,
    required this.onConfirm,
    required this.onCancel,
    this.onOpenPath,
  });

  final CatoMessage message;
  final bool busy;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;
  final void Function(String path)? onOpenPath;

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
                if (message.attachmentUrl != null ||
                    message.localAttachmentPath != null)
                  Padding(
                    padding: EdgeInsets.only(
                      bottom: message.content.trim().isEmpty ? 0 : 6,
                    ),
                    child: _AttachmentView(message: message),
                  ),
                // Sem texto não há bolha (resposta só com ação pendente ou só anexo):
                // antes sobrava uma bolha vazia, que lia como espaço em branco.
                if (message.content.trim().isNotEmpty)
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
                      color: isUser
                          ? DomusColors.amber
                          : DomusColors.textPrimary,
                    ),
                  ),
                if (message.recipes != null) ...[
                  const SizedBox(height: 8),
                  _RecipesBlockView(
                    block: message.recipes!,
                    onOpenPath: onOpenPath,
                  ),
                ],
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

/// Receitas do Cato (bloco "recipes"): uma linha tocável por receita, abre
/// Casa › Cozinha › Receita no WebView. Espelha CatoRecipes.vue do web.
class _RecipesBlockView extends StatelessWidget {
  const _RecipesBlockView({required this.block, this.onOpenPath});

  final CatoRecipesBlock block;
  final void Function(String path)? onOpenPath;

  @override
  Widget build(BuildContext context) {
    final single = block.recipes.length == 1 && block.total == 1;
    return Container(
      constraints: const BoxConstraints(maxWidth: 360),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: DomusColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: DomusColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
            child: Text(
              single ? 'RECEITA' : 'RECEITAS · ${block.total}',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.8,
                color: DomusColors.textSecondary,
              ),
            ),
          ),
          for (final r in block.recipes)
            Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: onOpenPath == null ? null : () => onOpenPath!(r.path),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: DomusColors.amberSubtle,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.restaurant_menu_rounded,
                            size: 18,
                            color: DomusColors.amber,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                r.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: DomusColors.textPrimary,
                                ),
                              ),
                              Text(
                                [
                                  r.meta,
                                  r.cooked,
                                ].where((t) => t.isNotEmpty).join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: DomusColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: DomusColors.textVeryMuted,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (block.total > block.recipes.length)
            TextButton(
              onPressed: onOpenPath == null
                  ? null
                  : () => onOpenPath!('/kitchen/recipes'),
              child: const Text('Ver todas na Cozinha'),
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
    // O modelo costuma abrir/fechar a resposta com linhas em branco e deixar
    // blocos de 3+ quebras; o web (marked) descarta isso, aqui cada '\n' vira
    // espaço de verdade. Normaliza: tira bordas e limita a uma linha em branco.
    final lines = widget.text
        .replaceAll('\r\n', '\n')
        .trim()
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .split('\n');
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
