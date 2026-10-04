import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Config central lida do `.env` (ver `.env.example`). Nada de valor
/// sensível hardcoded aqui — só leitura + fallback pro emulador Android.
class AppConfig {
  static String get webAppBaseUrl =>
      dotenv.env['WEB_APP_BASE_URL'] ?? 'http://10.0.2.2:4490';

  static String get supabaseUrl =>
      dotenv.env['SUPABASE_URL'] ?? 'http://10.0.2.2:54321';

  static String get supabaseAnonKey => dotenv.env['SUPABASE_ANON_KEY'] ?? '';

  /// Vazio = login Google desabilitado (botão fica desativado na AuthScreen),
  /// e-mail/senha continua funcionando. Ver .env.example.
  static String get googleWebClientId => dotenv.env['GOOGLE_WEB_CLIENT_ID'] ?? '';

  /// Mesma chave que o supabase-js usa por padrão pra persistir sessão no
  /// localStorage (`sb-<primeiro-segmento-do-hostname>-auth-token`) —
  /// calculada a partir de [supabaseUrl], nunca hardcoded, porque muda entre
  /// ambientes (local vs. produção). Ver mobile/README.md.
  static String get supabaseStorageKey {
    // Com URL por proxy (api-domus.fwahl.me) o host muda e a chave derivada
    // também; SUPABASE_STORAGE_KEY fixa o nome e tem que ser igual ao
    // VITE_SUPABASE_STORAGE_KEY do web.
    final override = dotenv.env['SUPABASE_STORAGE_KEY']?.trim();
    if (override != null && override.isNotEmpty) return override;
    final host = Uri.parse(supabaseUrl).host;
    final firstSegment = host.split('.').first;
    return 'sb-$firstSegment-auth-token';
  }

  /// Monta a URL de uma rota do app web já com `?embed=1` — o Vue
  /// (`src/composables/useEmbedded.ts`) lê isso pra esconder o header/menu
  /// próprios, já que o Flutter constrói os dele nativos.
  static String embeddedUrl(String path) {
    final base = webAppBaseUrl.endsWith('/')
        ? webAppBaseUrl.substring(0, webAppBaseUrl.length - 1)
        : webAppBaseUrl;
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    final separator = normalizedPath.contains('?') ? '&' : '?';
    return '$base$normalizedPath${separator}embed=1';
  }

  /// Versão exibida no rodapé do drawer.
  static const String appVersion = '1.0.0';
}
