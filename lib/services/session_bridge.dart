import 'dart:async';
import 'dart:convert';

import 'package:webview_flutter/webview_flutter.dart';

import '../config/app_config.dart';
import 'supabase_service.dart';

/// Lançada quando o handoff inicial pro WebView falha (ex.: `WEB_APP_BASE_URL`
/// aponta pra host/IP inalcançável). Deixa o chamador (AppRoot) mostrar uma
/// tela de erro própria em vez de deixar a página de erro nativa do WebView
/// ("Webpage not available") visível por trás da UI do app.
class WebViewHandoffException implements Exception {
  WebViewHandoffException(this.description);
  final String description;

  @override
  String toString() => 'WebViewHandoffException: $description';
}

/// Injeta a sessão do client Supabase NATIVO no `localStorage` do WebView —
/// é o que faz o app web (supabase-js) abrir já autenticado, sem tela de
/// login dentro do WebView. Ver "Decisão de arquitetura" em
/// mobile/README.md: o client nativo é o único dono do refresh; isso aqui só
/// espelha o que ele já tem, nunca lê nada de volta do WebView.
class SessionBridge {
  SessionBridge._();

  /// Roda o JS que grava a sessão atual na `storageKey` certa. Não espera
  /// nenhum carregamento — assume que o WebView já está numa página da
  /// origem certa (chamado depois do `onPageFinished` no handoff inicial, ou
  /// antes de um `loadRequest` de troca de aba já autenticada).
  static Future<void> injectSession(WebViewController controller) async {
    final session = SupabaseService.currentSession;
    if (session == null) return;
    final sessionJson = jsonEncode(session.toJson());
    // Double-encode: jsonEncode de uma String produz um literal JS/JSON
    // seguro (aspas, quebras de linha, etc. já escapados), evita montar o
    // JS na mão e quebrar com dado de usuário (nome com aspas, por exemplo).
    final storageKeyLiteral = jsonEncode(AppConfig.supabaseStorageKey);
    final sessionLiteral = jsonEncode(sessionJson);
    await controller.runJavaScript(
      'window.localStorage.setItem($storageKeyLiteral, $sessionLiteral);',
    );
  }

  /// Grava o workspace ativo no mesmo `localStorage` que o Pinia
  /// (`activeWorkspace`) — pra troca de espaço no header nativo refletir
  /// no Vue sem abrir o modal web.
  static Future<void> injectActiveWorkspace(
    WebViewController controller,
    Map<String, dynamic> workspace,
  ) async {
    final literal = jsonEncode(jsonEncode(workspace));
    await controller.runJavaScript(
      "window.localStorage.setItem('activeWorkspace', $literal);",
    );
  }

  static Future<void> clearActiveWorkspace(WebViewController controller) async {
    await controller.runJavaScript(
      "window.localStorage.removeItem('activeWorkspace');",
    );
  }

  /// Lê `activeWorkspace` do WebView (pode vir com aspas extras no Android).
  static Future<dynamic> readActiveWorkspaceRaw(
    WebViewController controller,
  ) async {
    return controller.runJavaScriptReturningResult(
      "window.localStorage.getItem('activeWorkspace')",
    );
  }

  /// Atualiza o ref reativo `showBalances` no Vue sem reload — ver
  /// `window.__domusSetShowBalances` em src/composables/useBalanceVisibility.ts.
  static Future<void> setShowBalances(
    WebViewController controller,
    bool show,
  ) async {
    await controller.runJavaScript(
      'window.__domusSetShowBalances && window.__domusSetShowBalances(${show ? 'true' : 'false'});',
    );
  }

  /// Handoff completo pro primeiro load: precisa carregar a origem certa
  /// ANTES de existir `localStorage` pra gravar nela, então são 2 cargas —
  /// a primeira só "abre a porta", a segunda já lê a sessão que acabamos de
  /// gravar. Usa um [NavigationDelegate] temporário só pra saber quando cada
  /// carga terminou; não mexe em nenhum delegate que o chamador já tenha
  /// setado antes (reaplica o original, se houver, ao final).
  static Future<void> handoffToWebView(WebViewController controller) async {
    final url = AppConfig.embeddedUrl('/');

    Future<void> loadAndWait() {
      final completer = Completer<void>();
      controller.setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (!completer.isCompleted) completer.complete();
          },
          onWebResourceError: (error) {
            // isForMainFrame == false é erro de subrecurso (ex.: favicon) —
            // não impede o handoff. Só falha de verdade pra requisição da
            // própria página (ex.: IP/host errado, servidor fora do ar).
            if (!completer.isCompleted && error.isForMainFrame != false) {
              completer.completeError(
                WebViewHandoffException(error.description),
              );
            }
          },
        ),
      );
      controller.loadRequest(Uri.parse(url));
      return completer.future;
    }

    await loadAndWait(); // 1ª carga: só pra existir a origem certa
    await injectSession(controller); // grava a sessão
    await loadAndWait(); // 2ª carga: agora já lê a sessão gravada
  }
}
