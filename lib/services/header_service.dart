import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'supabase_service.dart';

/// Dados/ações do header nativo (espelha o AppHeader.vue do web).
class HeaderService {
  HeaderService._();

  static SupabaseClient get _client => SupabaseService.client;

  static String? get _userId => _client.auth.currentUser?.id;

  /// Preferência `profiles.show_balances` (mesmo campo do BalanceVisibilityToggle).
  static Future<bool> loadShowBalances() async {
    final uid = _userId;
    if (uid == null) return true;
    final row = await _client
        .from('profiles')
        .select('show_balances')
        .eq('id', uid)
        .maybeSingle();
    return (row?['show_balances'] as bool?) ?? true;
  }

  static Future<bool> toggleShowBalances(bool currentlyVisible) async {
    final uid = _userId;
    if (uid == null) return currentlyVisible;
    final next = !currentlyVisible;
    await _client.from('profiles').update({'show_balances': next}).eq('id', uid);
    return next;
  }

  /// Workspaces do usuário (mesmo shape que o WorkspaceSelector web grava em
  /// `localStorage.activeWorkspace`).
  static Future<List<Map<String, dynamic>>> fetchWorkspaces() async {
    final uid = _userId;
    if (uid == null) return [];
    final rows = await _client
        .from('workspace_members')
        .select('role, workspace:workspaces(*)')
        .eq('user_id', uid);
    final list = <Map<String, dynamic>>[];
    for (final row in (rows as List)) {
      final ws = row['workspace'];
      if (ws is Map) {
        list.add({
          ...Map<String, dynamic>.from(ws),
          'user_role': row['role'],
        });
      }
    }
    list.sort((a, b) =>
        (a['name'] as String? ?? '').compareTo(b['name'] as String? ?? ''));
    return list;
  }

  /// Tipos que não entram no sino por padrão (mesma regra do web:
  /// `DEFAULT_OFF_TYPES` em supabase/functions/_shared/notification-recipients.ts).
  static const defaultOffTypes = {'goal_deadline'};

  /// Conta as não-lidas do usuário: ignora as dispensadas e as de tipos
  /// desligados nas configurações (`overrides`: tipo -> enabled; sem linha vale
  /// o padrão do tipo) — o sino do web esconde as duas coisas, então o badge
  /// precisa concordar com ele.
  static int countUnread(
    List<dynamic> rows,
    String uid,
    Map<String, bool> overrides,
  ) {
    var unread = 0;
    for (final row in rows) {
      final type = row['type'] as String?;
      final enabled = overrides[type] ?? !defaultOffTypes.contains(type);
      if (!enabled) continue;
      final reads = (row['notification_reads'] as List?) ?? const [];
      Map? mine;
      for (final r in reads) {
        if (r is Map && r['user_id'] == uid) {
          mine = r;
          break;
        }
      }
      if (mine?['dismissed_at'] != null) continue;
      if (mine?['read_at'] == null) unread++;
    }
    return unread;
  }

  /// Contagem de não-lidas pro badge do header.
  static Future<int> unreadNotificationCount(String workspaceId) async {
    final uid = _userId;
    if (uid == null) return 0;
    final rows = await _client
        .from('notifications')
        .select('id, type, notification_reads(read_at, dismissed_at, user_id)')
        .eq('workspace_id', workspaceId)
        .order('created_at', ascending: false)
        .limit(50);
    final settings = await _client
        .from('notification_settings')
        .select('type, enabled')
        .eq('workspace_id', workspaceId)
        .eq('user_id', uid);
    final overrides = <String, bool>{
      for (final row in (settings as List))
        row['type'] as String: row['enabled'] == true,
    };
    return countUnread(rows as List, uid, overrides);
  }

  /// Resolve o workspace ativo a partir do JSON do localStorage do WebView
  /// (ou null se inválido).
  static Map<String, dynamic>? parseActiveWorkspace(dynamic raw) {
    if (raw == null) return null;
    var s = raw.toString();
    if (s == 'null' || s.isEmpty) return null;
    // Android WebView costuma devolver a string já com aspas JSON extras.
    try {
      final decoded = jsonDecode(s);
      if (decoded is String) {
        final again = jsonDecode(decoded);
        if (again is Map) return Map<String, dynamic>.from(again);
      } else if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    return null;
  }
}
