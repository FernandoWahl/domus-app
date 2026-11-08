import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:image_picker/image_picker.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import 'screens/auth_screen.dart';
import 'screens/confirm_email_screen.dart';
import 'screens/shell_screen.dart';
import 'services/bank_notification_service.dart';
import 'services/push_service.dart';
import 'services/session_bridge.dart';
import 'services/supabase_service.dart';
import 'theme/domus_theme.dart';
import 'widgets/app_lock_gate.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Trava em retrato — a UI (WebView + telas nativas) nunca foi desenhada
  // pra paisagem. Reforça aqui além do android:screenOrientation no
  // manifest (alguns devices/launchers em multi-window ignoram só o
  // manifest).
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  // Barra de status na cor da superfície (mesmo cinza do header/pílula) —
  // transparente deixava o fundo quase-preto do app (#09090b) aparecer atrás
  // e parecer "preta". Barra de navegação do sistema (gesture bar) pintada
  // igual ao fundo do app — sem isso ela renderiza preto puro por padrão,
  // mais escuro que DomusColors.background, e quebra o efeito "flutuante" da
  // bottom nav (pílula com fundo do app visível ao redor vira uma pílula com
  // uma faixa preta colada nela).
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: DomusColors.surface,
      statusBarBrightness: Brightness.dark,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: DomusColors.background,
      systemNavigationBarIconBrightness: Brightness.light,
      systemNavigationBarDividerColor: Colors.transparent,
    ),
  );
  await dotenv.load(fileName: '.env');
  await SupabaseService.init();
  await PushService.init();
  await BankNotificationService.load();
  runApp(const DomusApp());
}

class DomusApp extends StatelessWidget {
  const DomusApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Domus',
      debugShowCheckedModeBanner: false,
      theme: buildDomusTheme(),
      // Bloqueio por digital: cobre o app todo (inclusive telas empilhadas).
      builder: (context, child) =>
          AppLockGate(child: child ?? const SizedBox.shrink()),
      home: const AppRoot(),
    );
  }
}

enum _Status { loading, needsAuth, needsConfirmation, handoffError, ready }

/// Decide, no boot do app, entre: sessão nativa já persistida (pula direto
/// pro handoff silencioso, sem pedir login de novo) ou `AuthScreen`. Ver
/// "Decisão de arquitetura" em mobile/README.md — o client Supabase nativo é
/// o único dono do ciclo de refresh; a sessão dele persiste normalmente
/// entre aberturas do app.
class AppRoot extends StatefulWidget {
  const AppRoot({super.key});

  @override
  State<AppRoot> createState() => _AppRootState();
}

class _AppRootState extends State<AppRoot> {
  late final WebViewController _controller;
  _Status _status = _Status.loading;
  String _pendingConfirmationEmail = '';

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted);
    _setupFileSelector();
    _bootstrap();
  }

  // `<input type="file">` (anexo do Cato, foto de item) — WKWebView (iOS)
  // já abre o seletor nativo sozinho, só precisa das chaves de permissão no
  // Info.plist. O WebView do Android não: sem esse hook o clique no input
  // não faz nada, silencioso. Galeria por padrão; câmera quando o input do
  // web pede (`capture`), sem precisar de BuildContext aqui no initState.
  void _setupFileSelector() {
    if (!Platform.isAndroid) return;
    final androidController = _controller.platform as AndroidWebViewController;
    androidController.setOnShowFileSelector((params) async {
      // <input capture> no web (ex.: "Tirar foto" da receita) → câmera;
      // o resto continua na galeria.
      final source = params.isCaptureEnabled
          ? ImageSource.camera
          : ImageSource.gallery;
      final picked = await ImagePicker().pickImage(
        source: source,
        imageQuality: 85,
      );
      if (picked == null) return [];
      return [Uri.file(picked.path).toString()];
    });
  }

  Future<void> _bootstrap() async {
    if (SupabaseService.currentSession != null) {
      await _goToShell();
    } else {
      setState(() => _status = _Status.needsAuth);
    }
  }

  Future<void> _goToShell() async {
    setState(() => _status = _Status.loading);
    try {
      await SessionBridge.handoffToWebView(_controller);
      if (mounted) setState(() => _status = _Status.ready);
    } on WebViewHandoffException {
      if (mounted) setState(() => _status = _Status.handoffError);
    }
  }

  void _onNeedsConfirmation(String email) {
    setState(() {
      _pendingConfirmationEmail = email;
      _status = _Status.needsConfirmation;
    });
  }

  void _backToLogin() {
    setState(() => _status = _Status.needsAuth);
  }

  @override
  Widget build(BuildContext context) {
    switch (_status) {
      case _Status.loading:
        return _SplashScreen(); // Tela 1 do mockup
      case _Status.needsAuth:
        return AuthScreen(
          onAuthenticated: _goToShell,
          onNeedsConfirmation: _onNeedsConfirmation,
        );
      case _Status.needsConfirmation:
        return ConfirmEmailScreen(
          email: _pendingConfirmationEmail,
          onBackToLogin: _backToLogin,
        );
      case _Status.handoffError:
        return _HandoffErrorScreen(onRetry: _goToShell);
      case _Status.ready:
        return ShellScreen(
          controller: _controller,
          onSignedOut: () {
            if (mounted) setState(() => _status = _Status.needsAuth);
          },
        );
    }
  }
}

// ─── Tela 1 · Splash / Handoff ────────────────────────────────────────────────

// ─── Tela de erro do handoff (IP/host do WEB_APP_BASE_URL inalcançável) ──────

class _HandoffErrorScreen extends StatelessWidget {
  const _HandoffErrorScreen({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DomusColors.background,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: DomusColors.errorSubtle,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(
                  Icons.cloud_off_rounded,
                  size: 30,
                  color: DomusColors.error,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Não foi possível conectar',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  color: DomusColors.textPrimary,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              const Text(
                'O endereço configurado do servidor não respondeu. '
                'Verifique o WEB_APP_BASE_URL/SUPABASE_URL no .env e tente de novo.',
                style: TextStyle(
                  fontSize: 14,
                  height: 22 / 14,
                  color: DomusColors.textSecondary,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: onRetry,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                ),
                child: const Text('Tentar de novo'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SplashScreen extends StatelessWidget {
  const _SplashScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DomusColors.background,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const DomusLogoLarge(),
            const SizedBox(height: 28),
            // Wordmark + tagline
            const Text(
              'DOMUS',
              style: TextStyle(
                fontSize: 26,
                letterSpacing: 0.24,
                fontWeight: FontWeight.w500,
                color: DomusColors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'O seu lar, organizado',
              style: TextStyle(fontSize: 13, color: DomusColors.textMuted),
            ),
            const SizedBox(height: 40),
            // Barra de progresso estilizada
            SizedBox(
              width: 180,
              child: Stack(
                children: [
                  Container(
                    height: 3,
                    decoration: BoxDecoration(
                      color: DomusColors.border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  // Segmento âmbar animado
                  Container(
                    width: 62,
                    height: 3,
                    decoration: BoxDecoration(
                      color: DomusColors.amber,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Restaurando sua sessão…',
              style: TextStyle(fontSize: 12, color: DomusColors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

/// Logo grande para o splash (72px).
class DomusLogoLarge extends StatelessWidget {
  const DomusLogoLarge({super.key});

  @override
  Widget build(BuildContext context) {
    // Reutiliza o DomusLogo do domus_widgets.dart
    return const _DomusLogoWidget(size: 72);
  }
}

class _DomusLogoWidget extends StatelessWidget {
  const _DomusLogoWidget({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(size: Size(size, size), painter: _LogoPainter());
  }
}

class _LogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 32.0;
    canvas.scale(scale, scale);

    final arcPaint = Paint()
      ..color = DomusColors.amber
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final arcPath = Path();
    arcPath.moveTo(6, 26);
    arcPath.lineTo(26, 26);
    arcPath.lineTo(26, 16);
    arcPath.cubicTo(26, 10.477, 21.523, 6, 16, 6);
    arcPath.cubicTo(10.477, 6, 6, 10.477, 6, 16);
    arcPath.lineTo(6, 26);
    arcPath.close();
    canvas.drawPath(arcPath, arcPaint);

    final linePaint = Paint()
      ..color = DomusColors.amber
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(16, 6), const Offset(16, 13), linePaint);

    final dotPaint = Paint()
      ..color = DomusColors.indigo
      ..style = PaintingStyle.fill;
    canvas.drawCircle(const Offset(16, 20), 3, dotPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
