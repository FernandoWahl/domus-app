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

  /// Contagem de não-lidas (não dismissed) pro badge — espelha a lógica
  /// resumida do `useUserNotifications` (sem filtrar por settings desligadas,
  /// o suficiente pro badge do header).
  static Future<int> unreadNotificationCount(String workspaceId) async {
    final uid = _userId;
    if (uid == null) return 0;
    final rows = await _client
        .from('notifications')
        .select('id, notification_reads(read_at, dismissed_at, user_id)')
        .eq('workspace_id', workspaceId)
        .order('created_at', ascending: false)
        .limit(50);
    var unread = 0;
    for (final row in (rows as List)) {
      final reads = (row['notification_reads'] as List?) ?? const [];
      Map<String, dynamic>? mine;
      for (final r in reads) {
        if (r is Map && r['user_id'] == uid) {
          mine = Map<String, dynamic>.from(r);
          break;
        }
      }
      if (mine?['dismissed_at'] != null) continue;
      if (mine?['read_at'] == null) unread++;
    }
    return unread;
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
