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

class CatoMessage {
  CatoMessage({
    required this.id,
    required this.content,
    required this.isUser,
    this.pendingAction,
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
  );

  final String id;
  final String content;
  final bool isUser;
  CatoPendingAction? pendingAction;
}

class CatoSendResult {
  const CatoSendResult({
    required this.conversationId,
    required this.response,
    this.pendingAction,
  });

  final String conversationId;
  final String response;
  final CatoPendingAction? pendingAction;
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
  }) async {
    try {
      final res = await _client.invoke(
        'chat',
        body: {
          'message': message,
          'workspaceId': workspaceId,
          'conversationId': conversationId,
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
}
