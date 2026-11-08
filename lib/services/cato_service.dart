import 'dart:io';
import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'supabase_service.dart';

/// Chama a mesma function 'chat' que o web (Chat.vue) e o Telegram usam —
/// lógica (prompt/tools/confirmação) mora em supabase/functions/_shared/
/// cato-core.ts, compartilhada entre os 3 canais. Esse arquivo só cobre o
/// contrato HTTP: supabase/functions/chat/index.ts (raiz do repo) é a fonte
/// de verdade do formato de request/response — mudou lá, muda aqui.
class CatoNotConfiguredException implements Exception {
  const CatoNotConfiguredException();
}

class CatoException implements Exception {
  const CatoException(this.message);
  final String message;
  @override
  String toString() => message;
}

class CatoCard {
  const CatoCard({
    required this.title,
    this.subtitle,
    required this.items,
    this.footer,
  });

  factory CatoCard.fromJson(Map<String, dynamic> json) => CatoCard(
    title: json['title'] as String? ?? '',
    subtitle: json['subtitle'] as String?,
    items: ((json['items'] as List?) ?? const [])
        .map((e) => CatoCardItem.fromJson(e as Map<String, dynamic>))
        .toList(),
    footer: json['footer'] as String?,
  );

  final String title;
  final String? subtitle;
  final List<CatoCardItem> items;
  final String? footer;

  Map<String, dynamic> toJson() => {
    'title': title,
    if (subtitle != null) 'subtitle': subtitle,
    'items': items.map((i) => i.toJson()).toList(),
    if (footer != null) 'footer': footer,
  };
}

class CatoCardItem {
  const CatoCardItem({required this.label, required this.value, this.color});

  factory CatoCardItem.fromJson(Map<String, dynamic> json) => CatoCardItem(
    label: json['label'] as String? ?? '',
    value: json['value']?.toString() ?? '',
    color: json['color'] as String?,
  );

  final String label;
  final String value;
  // 'positive' | 'negative' | 'neutral' | 'warning' (CatoCard.vue)
  final String? color;

  Map<String, dynamic> toJson() => {
    'label': label,
    'value': value,
    if (color != null) 'color': color,
  };
}

class CatoPendingAction {
  const CatoPendingAction({
    required this.action,
    required this.summary,
    required this.payload,
    this.card,
  });

  factory CatoPendingAction.fromJson(Map<String, dynamic> json) =>
      CatoPendingAction(
        action: json['action'] as String? ?? '',
        summary: json['summary'] as String? ?? '',
        payload: json['payload'],
        card: json['card'] != null
            ? CatoCard.fromJson(json['card'] as Map<String, dynamic>)
            : null,
      );

  final String action;
  final String summary;
  final dynamic payload;
  final CatoCard? card;
}

/// Uma receita do bloco "recipes" (tools search_recipes/get_recipe do Cato —
/// supabase/functions/_shared/cato-recipes.ts › recipesBlock).
class CatoRecipeRow {
  const CatoRecipeRow({
    required this.id,
    required this.title,
    required this.meta,
    required this.cooked,
    required this.path,
  });

  final String id;
  final String title;
  final String meta;
  final String cooked;

  /// Rota web da receita (sempre `/kitchen/recipes/{id}`).
  final String path;
}

class CatoRecipesBlock {
  const CatoRecipesBlock({required this.total, required this.recipes});

  final int total;
  final List<CatoRecipeRow> recipes;

  static final _safePath = RegExp(r'^/kitchen/recipes/[A-Za-z0-9-]+$');

  /// Junta os blocos "recipes" de `uiBlocks`/`ui_blocks`. Outros tipos
  /// (card, chart, links) seguem ignorados no app. Só aceita caminho de
  /// receita — o bloco nunca leva o app pra outra tela.
  static CatoRecipesBlock? fromUiBlocks(dynamic blocks) {
    if (blocks is! List) return null;
    var total = 0;
    final rows = <CatoRecipeRow>[];
    for (final block in blocks) {
      if (block is! Map || block['type'] != 'recipes') continue;
      final list = block['recipes'];
      if (list is! List) continue;
      for (final r in list) {
        if (r is! Map) continue;
        final id = r['id'];
        final title = r['title'];
        final path = r['path'];
        if (id is! String || title is! String || path is! String) continue;
        if (!_safePath.hasMatch(path)) continue;
        rows.add(
          CatoRecipeRow(
            id: id,
            title: title,
            meta: r['meta'] is String ? r['meta'] as String : '',
            cooked: r['cooked'] is String ? r['cooked'] as String : '',
            path: path,
          ),
        );
      }
      final t = block['total'];
      total += t is num ? t.toInt() : 0;
    }
    if (rows.isEmpty) return null;
    return CatoRecipesBlock(
      total: total < rows.length ? rows.length : total,
      recipes: rows,
    );
  }
}

class CatoMessage {
  CatoMessage({
    required this.id,
    required this.content,
    required this.isUser,
    this.pendingAction,
    this.attachmentUrl,
    this.attachmentName,
    this.localAttachmentPath,
    this.recipes,
  });

  factory CatoMessage.fromHistoryJson(Map<String, dynamic> json) => CatoMessage(
    id: json['id'] as String,
    content: json['content'] as String? ?? '',
    isUser: json['is_user'] as bool? ?? false,
    pendingAction: json['pending_action'] != null
        ? CatoPendingAction.fromJson(
            json['pending_action'] as Map<String, dynamic>,
          )
        : null,
    attachmentUrl: json['attachment_url'] as String?,
    attachmentName: json['attachment_name'] as String?,
    recipes: CatoRecipesBlock.fromUiBlocks(json['ui_blocks']),
  );

  final String id;
  final String content;
  final bool isUser;
  CatoPendingAction? pendingAction;

  /// Caminho do anexo no bucket privado `chat-attachments`.
  final String? attachmentUrl;
  final String? attachmentName;

  /// Arquivo local recém-escolhido: mostra a miniatura na hora, sem esperar a
  /// URL assinada. Só existe nas mensagens enviadas nesta sessão.
  final String? localAttachmentPath;

  /// Receitas que o Cato achou/abriu (card tocável que abre a Cozinha).
  final CatoRecipesBlock? recipes;
}

/// Item da lista de conversas (chat_conversations) — mesmo recorte que o web
/// usa pro histórico: id, título e última atividade.
class CatoConversation {
  const CatoConversation({
    required this.id,
    required this.title,
    required this.updatedAt,
  });

  factory CatoConversation.fromJson(Map<String, dynamic> json) =>
      CatoConversation(
        id: json['id'] as String,
        title: json['title'] as String?,
        updatedAt:
            DateTime.tryParse(json['updated_at'] as String? ?? '')?.toLocal() ??
            DateTime.now(),
      );

  final String id;
  final String? title;
  final DateTime updatedAt;
}

/// Comando fixo do Cato (os mesmos do Telegram, sem IA) — catálogo vindo da
/// function chat (action 'list_commands'), fonte única entre os canais.
class CatoCommand {
  const CatoCommand({
    required this.command,
    required this.emoji,
    required this.description,
    required this.usage,
    required this.requiresArgs,
  });

  factory CatoCommand.fromJson(Map<String, dynamic> json) => CatoCommand(
    command: json['command'] as String,
    emoji: json['emoji'] as String? ?? '',
    description: json['description'] as String? ?? '',
    usage: json['usage'] as String?,
    requiresArgs: json['requiresArgs'] as bool? ?? false,
  );

  final String command;
  final String emoji;
  final String description;

  /// Placeholder dos argumentos (ex: "[cartão]"); null = não recebe.
  final String? usage;
  final bool requiresArgs;
}

class CatoSendResult {
  const CatoSendResult({
    required this.conversationId,
    required this.response,
    this.pendingAction,
    this.recipes,
  });

  final String conversationId;
  final String response;
  final CatoPendingAction? pendingAction;
  final CatoRecipesBlock? recipes;
}

class CatoService {
  CatoService._();

  static FunctionsClient get _client => SupabaseService.client.functions;

  static CatoException _toException(Object error) {
    if (error is FunctionException) {
      final details = error.details;
      final code = details is Map ? details['error'] as String? : null;
      if (code == 'openrouter_not_configured') {
        return const CatoException(
          'Essa casa ainda não tem uma chave de IA configurada. Abre Configurações → Chave de IA pra ativar o Cato.',
        );
      }
      return CatoException(
        code ?? error.reasonPhrase ?? 'Erro de comunicação com o Cato.',
      );
    }
    return CatoException(error.toString());
  }

  /// Conversa mais recente da casa (continuidade com o que já foi
  /// conversado no web/Telegram) — mesmo critério do localStorage do web,
  /// só que lido do servidor em vez de guardado localmente.
  static Future<String?> latestConversationId(String workspaceId) async {
    try {
      final res = await _client.invoke(
        'chat',
        body: {'action': 'list_conversations', 'workspaceId': workspaceId},
      );
      final list = (res.data as Map?)?['conversations'] as List?;
      if (list == null || list.isEmpty) return null;
      return (list.first as Map)['id'] as String?;
    } catch (_) {
      return null; // best-effort — conversa nova se der qualquer erro
    }
  }

  static Future<List<CatoMessage>> getHistory({
    required String workspaceId,
    required String conversationId,
  }) async {
    try {
      final res = await _client.invoke(
        'chat',
        body: {
          'action': 'get_history',
          'workspaceId': workspaceId,
          'conversationId': conversationId,
        },
      );
      final list = (res.data as Map?)?['messages'] as List? ?? const [];
      return list
          .map((m) => CatoMessage.fromHistoryJson(m as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return const []; // histórico é nice-to-have — erro aqui não trava o chat
    }
  }

  static Future<CatoSendResult> sendMessage({
    required String workspaceId,
    String? conversationId,
    required String message,
    String? attachmentUrl,
    String? attachmentName,
  }) async {
    try {
      final res = await _client.invoke(
        'chat',
        body: {
          'message': message,
          'workspaceId': workspaceId,
          'conversationId': conversationId,
          'attachmentUrl': attachmentUrl,
          'attachmentName': attachmentName,
        },
      );
      final data = res.data as Map;
      return CatoSendResult(
        conversationId: data['conversationId'] as String,
        response: data['response'] as String? ?? '',
        pendingAction: data['pendingAction'] != null
            ? CatoPendingAction.fromJson(
                data['pendingAction'] as Map<String, dynamic>,
              )
            : null,
        recipes: CatoRecipesBlock.fromUiBlocks(data['uiBlocks']),
      );
    } catch (e) {
      throw _toException(e);
    }
  }

  static Future<String> confirmAction({
    required String workspaceId,
    required String conversationId,
    required CatoPendingAction pendingAction,
  }) async {
    try {
      final res = await _client.invoke(
        'chat',
        body: {
          'action': 'execute_action',
          'actionType': pendingAction.action,
          'payload': pendingAction.payload,
          'workspaceId': workspaceId,
          'conversationId': conversationId,
          'card': pendingAction.card?.toJson(),
        },
      );
      return (res.data as Map)['response'] as String? ?? 'Feito.';
    } catch (e) {
      throw _toException(e);
    }
  }

  /// Lista as conversas da casa, mais recentes primeiro (mesma query do web).
  static Future<List<CatoConversation>> listConversations(
    String workspaceId,
  ) async {
    try {
      final rows = await SupabaseService.client
          .from('chat_conversations')
          .select('id, title, updated_at')
          .eq('workspace_id', workspaceId)
          .order('updated_at', ascending: false)
          .limit(50);
      return (rows as List)
          .map((r) => CatoConversation.fromJson(r as Map<String, dynamic>))
          .toList();
    } catch (e) {
      throw _toException(e);
    }
  }

  /// Apaga uma conversa. Remove antes os anexos do storage: o delete em
  /// cascade só limpa as linhas de chat_messages, não o objeto no bucket.
  static Future<void> deleteConversation(String conversationId) async {
    try {
      await _removeAttachments(
        SupabaseService.client
            .from('chat_messages')
            .select('attachment_url')
            .eq('conversation_id', conversationId)
            .not('attachment_url', 'is', null),
      );
      await SupabaseService.client
          .from('chat_conversations')
          .delete()
          .eq('id', conversationId);
    } catch (e) {
      throw _toException(e);
    }
  }

  /// Apaga todas as conversas da casa (e os anexos delas).
  static Future<void> deleteAllConversations(String workspaceId) async {
    try {
      final ids = (await listConversations(workspaceId)).map((c) => c.id);
      if (ids.isEmpty) return;
      await _removeAttachments(
        SupabaseService.client
            .from('chat_messages')
            .select('attachment_url')
            .inFilter('conversation_id', ids.toList())
            .not('attachment_url', 'is', null),
      );
      await SupabaseService.client
          .from('chat_conversations')
          .delete()
          .eq('workspace_id', workspaceId);
    } catch (e) {
      throw _toException(e);
    }
  }

  static Future<void> _removeAttachments(
    PostgrestFilterBuilder<List<Map<String, dynamic>>> query,
  ) async {
    final rows = await query;
    final paths = rows
        .map((r) => r['attachment_url'] as String?)
        .whereType<String>()
        .where((p) => p.isNotEmpty)
        .toList();
    if (paths.isNotEmpty) {
      await SupabaseService.client.storage
          .from('chat-attachments')
          .remove(paths);
    }
  }

  /// A casa tem IA disponível (OpenRouter com chave, ou 9Router conectado e
  /// escolhido)? Mesma regra do workspace store do web: sem isso o Cato nem
  /// mostra o chat. `null` = não deu pra checar (rede) — não bloqueia o chat.
  static Future<bool?> hasAiProvider(String workspaceId) async {
    try {
      final res = await _client.invoke(
        'ai-provider-settings',
        body: {'action': 'status', 'workspaceId': workspaceId},
      );
      final data = res.data as Map?;
      final openrouter = (data?['openrouter'] as Map?)?['configured'] == true;
      final router =
          data?['provider'] == '9router' &&
          (data?['router'] as Map?)?['configured'] == true;
      return openrouter || router;
    } catch (_) {
      // Function nova indisponível: cai na checagem antiga, só OpenRouter.
    }
    try {
      final res = await _client.invoke(
        'openrouter-credentials',
        body: {'action': 'status', 'workspaceId': workspaceId},
      );
      return (res.data as Map?)?['configured'] == true;
    } catch (_) {
      return null;
    }
  }

  /// Limite do web (Chat.vue): 10MB por anexo.
  static const maxAttachmentBytes = 10 * 1024 * 1024;

  /// Tipos de imagem que o servidor entende (ele deduz o mime pela extensão).
  static const imageExtensions = ['jpg', 'jpeg', 'png', 'webp'];

  /// Sobe a imagem pro bucket privado `chat-attachments` no mesmo formato de
  /// caminho do web (`<workspace>/<id>-<nome>`) e devolve o caminho, que vai
  /// no `attachmentUrl` da mensagem.
  static Future<String> uploadAttachment({
    required String workspaceId,
    required File file,
    required String name,
  }) async {
    try {
      final id =
          '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 32).toRadixString(16)}';
      final path = '$workspaceId/$id-$name';
      await SupabaseService.client.storage
          .from('chat-attachments')
          .upload(path, file);
      return path;
    } catch (e) {
      throw _toException(e);
    }
  }

  /// URL assinada (1h) pra exibir um anexo do bucket privado.
  static Future<String?> signedAttachmentUrl(String path) async {
    try {
      return await SupabaseService.client.storage
          .from('chat-attachments')
          .createSignedUrl(path, 3600);
    } catch (_) {
      return null;
    }
  }

  /// Catálogo dos comandos fixos (mesmos do Telegram).
  static Future<List<CatoCommand>> listCommands(String workspaceId) async {
    try {
      final res = await _client.invoke(
        'chat',
        body: {'action': 'list_commands', 'workspaceId': workspaceId},
      );
      final list = (res.data as Map?)?['commands'] as List? ?? const [];
      return list
          .map((c) => CatoCommand.fromJson(c as Map<String, dynamic>))
          .toList();
    } catch (e) {
      throw _toException(e);
    }
  }
}
