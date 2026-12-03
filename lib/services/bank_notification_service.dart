import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_config.dart';
import 'supabase_service.dart';

/// Estado do leitor de notificações no aparelho (vem do Kotlin).
class BankNotificationStatus {
  const BankNotificationStatus({
    required this.accessGranted,
    required this.configured,
    required this.queued,
    required this.unauthorized,
  });

  /// A pessoa liberou "Acesso às notificações" para o Domus nas configurações.
  final bool accessGranted;

  /// Token do aparelho entregue ao serviço (recurso ligado).
  final bool configured;

  /// Avisos capturados que ainda não foram enviados.
  final int queued;

  /// O servidor recusou o token (aparelho revogado).
  final bool unauthorized;

  static const off = BankNotificationStatus(
    accessGranted: false,
    configured: false,
    queued: 0,
    unauthorized: false,
  );
}

/// Notificações do celular com valor em R$ viram lançamentos pendentes em
/// "A conferir".
///
/// O serviço Kotlin (BankNotificationListener) captura e envia o texto para a
/// edge function bank-notification-intake, autenticado por um token de
/// aparelho: o token em claro só existe no SharedPreferences nativo; no banco
/// (`ingest_devices`) fica o hash, e aqui só guardamos o hash para poder
/// revogar. Fora do Android tudo é no-op.
class BankNotificationService {
  BankNotificationService._();

  static const _channel = MethodChannel('app.usedomus.domus/notif_listener');
  static const _enabledKey = 'bank_notifications_enabled';
  static const _hashKey = 'bank_notifications_token_hash';

  /// Recurso ligado neste aparelho (o menu observa).
  static final ValueNotifier<bool> enabled = ValueNotifier<bool>(false);

  static bool get _supported => Platform.isAndroid;

  /// 32 bytes aleatórios, base64url sem padding (43 caracteres).
  static String generateToken([Random? random]) {
    final rng = random ?? Random.secure();
    final bytes = List<int>.generate(32, (_) => rng.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  /// sha256 em hex — o mesmo que a função calcula do Bearer.
  static String hashToken(String token) => sha256.convert(utf8.encode(token)).toString();

  static String get _intakeUrl => '${AppConfig.supabaseUrl}/functions/v1/bank-notification-intake';

  /// Lê o estado salvo. Chamar uma vez no boot.
  static Future<void> load() async {
    if (!_supported) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      enabled.value = prefs.getBool(_enabledKey) ?? false;
    } catch (_) {
      enabled.value = false;
    }
  }

  static Future<BankNotificationStatus> status() async {
    if (!_supported) return BankNotificationStatus.off;
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('status');
      if (raw == null) return BankNotificationStatus.off;
      return BankNotificationStatus(
        accessGranted: raw['accessGranted'] == true,
        configured: raw['configured'] == true,
        queued: (raw['queued'] as num?)?.toInt() ?? 0,
        unauthorized: raw['unauthorized'] == true,
      );
    } on PlatformException {
      return BankNotificationStatus.off;
    }
  }

  static Future<List<String>> _blockedPackages() async {
    final user = SupabaseService.client.auth.currentUser;
    if (user == null) return const [];
    try {
      final rows = await SupabaseService.client
          .from('blocked_notification_apps')
          .select('package_name')
          .eq('user_id', user.id);
      return [for (final row in (rows as List)) row['package_name'] as String];
    } catch (e) {
      debugPrint('Não consegui ler os apps ignorados: $e');
      return const [];
    }
  }

  /// Liga o recurso: cria o aparelho no servidor, entrega o token ao serviço e,
  /// se faltar, abre a tela do Android para liberar o acesso às notificações.
  /// Devolve o estado final (a tela avisa a pessoa se `accessGranted` for false).
  static Future<BankNotificationStatus> enable(String workspaceId) async {
    if (!_supported) return BankNotificationStatus.off;
    final user = SupabaseService.client.auth.currentUser;
    if (user == null) return BankNotificationStatus.off;

    final token = generateToken();
    final hash = hashToken(token);
    await SupabaseService.client.from('ingest_devices').insert({
      'user_id': user.id,
      'workspace_id': workspaceId,
      'token_hash': hash,
      'label': 'Android',
    });
    try {
      await _channel.invokeMethod('configure', {
        'url': _intakeUrl,
        'token': token,
        'blocked': await _blockedPackages(),
      });
    } catch (e) {
      // Sem o serviço configurado o aparelho no servidor não serve: desfaz.
      await SupabaseService.client.from('ingest_devices').delete().eq('token_hash', hash);
      rethrow;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey, true);
    await prefs.setString(_hashKey, hash);
    enabled.value = true;

    var current = await status();
    if (!current.accessGranted) {
      await _channel.invokeMethod('openSettings');
      current = await status();
    }
    return current;
  }

  /// Desliga: revoga o aparelho no servidor (precisa do JWT, então vem ANTES do
  /// signOut) e apaga token e fila do serviço.
  static Future<void> disable() async {
    if (!_supported) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final hash = prefs.getString(_hashKey);
      if (hash != null) {
        try {
          await SupabaseService.client.from('ingest_devices').delete().eq('token_hash', hash);
        } catch (e) {
          debugPrint('Não consegui remover o aparelho de leitura de notificações: $e');
        }
      }
      await prefs.remove(_hashKey);
      await prefs.setBool(_enabledKey, false);
    } catch (_) {
      // sem persistência só vale nesta sessão
    }
    try {
      await _channel.invokeMethod('clear');
    } catch (_) {}
    enabled.value = false;
  }

  /// App voltou ao primeiro plano: se o servidor revogou o token, desliga; senão
  /// tenta esvaziar a fila.
  static Future<void> onResume() async {
    if (!_supported || !enabled.value) return;
    final current = await status();
    if (current.unauthorized || !current.configured) {
      await disable();
      return;
    }
    try {
      await _channel.invokeMethod('flush');
    } catch (_) {}
  }

  /// Trocou de espaço: os próximos avisos caem no espaço novo.
  static Future<void> updateWorkspace(String workspaceId) async {
    if (!_supported || !enabled.value) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final hash = prefs.getString(_hashKey);
      if (hash == null) return;
      await SupabaseService.client
          .from('ingest_devices')
          .update({'workspace_id': workspaceId}).eq('token_hash', hash);
    } catch (e) {
      debugPrint('Não consegui atualizar o espaço da leitura de notificações: $e');
    }
  }
}
