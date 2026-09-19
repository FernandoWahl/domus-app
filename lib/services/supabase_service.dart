import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';

/// Client Supabase nativo — login/cadastro rolam aqui (não mais dentro do
/// WebView), porque o Google bloqueia OAuth em WebView genérico
/// (`disallowed_useragent`). Depois de logado, a sessão é injetada no
/// WebView por `SessionBridge` (ver session_bridge.dart) — o client nativo
/// segue com sessão própria persistida (`persistSession`/`autoRefreshToken`
/// padrão do pacote) e é o ÚNICO responsável por renovar o token dali em
/// diante; o supabase-js dentro do WebView tem `autoRefreshToken: false`
/// quando `embed=1` (ver src/lib/supabase.ts no repo raiz) — evita os dois
/// lados brigando pelo mesmo `refresh_token` sob rotação.
class SupabaseService {
  SupabaseService._();

  static bool _googleInitialized = false;

  static Future<void> init() async {
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      // `anonKey` foi renomeado — mesmo valor (a chave pública), só nome
      // novo desde supabase_flutter 2.17.
      publishableKey: AppConfig.supabaseAnonKey,
    );
  }

  static SupabaseClient get client => Supabase.instance.client;

  static Session? get currentSession => client.auth.currentSession;

  static Stream<AuthState> get authStateChanges => client.auth.onAuthStateChange;

  /// true quando `GOOGLE_WEB_CLIENT_ID` está preenchido — controla se o
  /// botão "Entrar com Google" aparece habilitado na AuthScreen.
  static bool get googleSignInAvailable => AppConfig.googleWebClientId.isNotEmpty;

  static Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) {
    return client.auth.signInWithPassword(email: email, password: password);
  }

  /// Mesma forma de `useAuth.ts` no web: `fullName`/`familyName` viram
  /// `user_metadata.full_name`/`family_name`. Se `AuthResponse.session` vier
  /// null, é porque `enable_confirmations=true` no Supabase exige confirmar
  /// o e-mail antes de logar — quem chama decide o que fazer (ver
  /// AuthScreen: mostra ConfirmEmailScreen nesse caso).
  static Future<AuthResponse> signUp({
    required String email,
    required String password,
    required String fullName,
    required String familyName,
  }) {
    return client.auth.signUp(
      email: email,
      password: password,
      data: {'full_name': fullName, 'family_name': familyName},
    );
  }

  /// Login nativo com Google — o único jeito que funciona de verdade em
  /// WebView (o fluxo `signInWithOAuth` web é bloqueado pelo Google dentro
  /// de WebView). Usa o client OAuth "Web application" (mesmo já configurado
  /// pro Supabase, `GOOGLE_WEB_CLIENT_ID`) como `serverClientId` — é isso que
  /// dá ao `idToken` a audience que o Supabase aceita.
  static Future<AuthResponse> signInWithGoogle() async {
    if (!googleSignInAvailable) {
      throw StateError('GOOGLE_WEB_CLIENT_ID não configurado — ver mobile/.env.example.');
    }
    final googleSignIn = GoogleSignIn.instance;
    if (!_googleInitialized) {
      await googleSignIn.initialize(serverClientId: AppConfig.googleWebClientId);
      _googleInitialized = true;
    }
    final account = await googleSignIn.authenticate();
    final idToken = account.authentication.idToken;
    if (idToken == null) {
      throw StateError('Google não devolveu idToken.');
    }
    return client.auth.signInWithIdToken(
      provider: OAuthProvider.google,
      idToken: idToken,
    );
  }
}
