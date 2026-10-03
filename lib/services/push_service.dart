import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'supabase_service.dart';

/// Push nativo do Android (Firebase Cloud Messaging).
///
/// O token do aparelho é gravado em `push_subscriptions` (kind='fcm', token em
/// `endpoint`) com o JWT do usuário logado; a edge function `web-push-notify`
/// envia pra lá junto com o web push. Sem `google-services.json` (ou fora do
/// Android) tudo aqui vira no-op: o app segue funcionando sem push.
class PushService {
  PushService._();

  static const channelId = 'domus_default';
  static const _channelName = 'Avisos do Domus';

  static final _local = FlutterLocalNotificationsPlugin();
  static bool _available = false;
  static String? _registeredToken;
  static StreamSubscription<AuthState>? _authSub;

  /// Rota (ex.: `/budgets/123`) pedida pelo toque numa notificação, ainda não
  /// aberta. O shell consome e zera.
  static final ValueNotifier<String?> pendingPath = ValueNotifier(null);

  /// Sobe a cada push recebido com o app aberto — o shell usa pra atualizar o
  /// badge de não-lidas do header na hora.
  static final ValueNotifier<int> foregroundTick = ValueNotifier(0);

  /// Só aceita rota interna do app (começa com `/`, sem host nem esquema, sem
  /// `//`). Qualquer outra coisa vira null — o `data.url` vem de fora do app.
  static String? sanitizePath(Object? raw) {
    if (raw is! String) return null;
    final path = raw.trim();
    if (!path.startsWith('/') || path.startsWith('//')) return null;
    if (path.contains('\\') || path.contains(RegExp(r'[\r\n]'))) return null;
    final uri = Uri.tryParse(path);
    if (uri == null || uri.hasScheme || uri.hasAuthority) return null;
    return path;
  }

  static Future<void> init() async {
    if (!Platform.isAndroid) return;
    try {
      await Firebase.initializeApp();
    } catch (e) {
      debugPrint('Push desligado (Firebase não configurado): $e');
      return;
    }
    _available = true;

    await _local.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_domus'),
      ),
      onDidReceiveNotificationResponse: (response) =>
          _openPath(response.payload),
    );
    await _local
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(
          const AndroidNotificationChannel(
            channelId,
            _channelName,
            importance: Importance.high,
          ),
        );

    // Primeiro plano: o FCM não mostra sozinho com o app aberto.
    FirebaseMessaging.onMessage.listen(_showForeground);
    // Toque com o app em segundo plano / fechado.
    FirebaseMessaging.onMessageOpenedApp.listen(
      (message) => _openPath(message.data['url']),
    );
    final initial = await FirebaseMessaging.instance.getInitialMessage();
    if (initial != null) _openPath(initial.data['url']);

    FirebaseMessaging.instance.onTokenRefresh.listen(
      (token) => unawaited(_saveToken(token)),
    );
    _authSub = SupabaseService.authStateChanges.listen((state) {
      if (state.session != null && state.event != AuthChangeEvent.tokenRefreshed) {
        unawaited(register());
      }
    });
    if (SupabaseService.currentSession != null) unawaited(register());
  }

  static void _openPath(Object? raw) {
    final path = sanitizePath(raw);
    if (path != null) pendingPath.value = path;
  }

  static Future<void> _showForeground(RemoteMessage message) async {
    foregroundTick.value++;
    final notification = message.notification;
    if (notification == null) return;
    await _local.show(
      id: (message.data['tag'] ?? message.messageId ?? '').hashCode,
      title: notification.title,
      body: notification.body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          channelId,
          _channelName,
          importance: Importance.high,
          priority: Priority.high,
          icon: 'ic_stat_domus',
        ),
      ),
      payload: message.data['url'] as String?,
    );
  }

  /// Pede permissão (Android 13+) e grava o token do aparelho pro usuário logado.
  static Future<void> register() async {
    if (!_available) return;
    try {
      final settings = await FirebaseMessaging.instance.requestPermission();
      if (settings.authorizationStatus == AuthorizationStatus.denied) return;
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null) await _saveToken(token);
    } catch (e) {
      debugPrint('Não consegui registrar o push: $e');
    }
  }

  static Future<void> _saveToken(String token) async {
    final user = SupabaseService.client.auth.currentUser;
    if (user == null) return;
    try {
      await SupabaseService.client.from('push_subscriptions').upsert({
        'user_id': user.id,
        'endpoint': token,
        'kind': 'fcm',
        'user_agent': 'android',
      }, onConflict: 'endpoint');
      _registeredToken = token;
    } catch (e) {
      debugPrint('Não consegui salvar o token de push: $e');
    }
  }

  /// Logout: apaga a linha do token (precisa do JWT, então vem ANTES do
  /// signOut) e invalida o token no FCM, pro próximo login gerar um novo e
  /// ninguém receber aviso do usuário anterior neste aparelho.
  static Future<void> unregister() async {
    if (!_available) return;
    try {
      final token = _registeredToken ?? await FirebaseMessaging.instance.getToken();
      if (token != null) {
        await SupabaseService.client
            .from('push_subscriptions')
            .delete()
            .eq('endpoint', token);
      }
    } catch (e) {
      debugPrint('Não consegui remover o token de push: $e');
    }
    try {
      await FirebaseMessaging.instance.deleteToken();
    } catch (_) {}
    _registeredToken = null;
  }

  @visibleForTesting
  static Future<void> dispose() async => _authSub?.cancel();
}
