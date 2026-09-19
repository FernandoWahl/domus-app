import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../services/supabase_service.dart';
import '../theme/domus_theme.dart';
import '../utils/supabase_error_messages.dart';
import '../widgets/domus_widgets.dart';
import 'forgot_password_screen.dart';



/// Telas de autenticação nativas do Domus.
///
/// Controla internamente as 3 sub-telas de auth:
///  - Login (tela 2 do mockup)
///  - Cadastro (tela 3)
///  - Confirmar e-mail (tela 4) — levantada como screen separada
///
/// Login com Google é nativo porque o Google bloqueia o fluxo OAuth dentro
/// de WebView genérico (erro `disallowed_useragent`).
class AuthScreen extends StatefulWidget {
  const AuthScreen({
    super.key,
    required this.onAuthenticated,
    required this.onNeedsConfirmation,
  });

  final VoidCallback onAuthenticated;
  final void Function(String email) onNeedsConfirmation;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

enum _AuthView { signIn, signUp }

class _AuthScreenState extends State<AuthScreen> {
  _AuthView _view = _AuthView.signIn;
  bool _submitting = false;
  bool _agreeToTerms = false;
  bool _rememberMe = true;
  String? _error;

  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _firstNameCtrl = TextEditingController();
  final _lastNameCtrl = TextEditingController();
  final _familyNameCtrl = TextEditingController();

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _firstNameCtrl.dispose();
    _lastNameCtrl.dispose();
    _familyNameCtrl.dispose();
    super.dispose();
  }

  void _switchView(_AuthView view) {
    setState(() {
      _view = view;
      _error = null;
    });
  }

  Future<void> _submit() async {
    if (_view == _AuthView.signUp && !_agreeToTerms) {
      setState(() => _error = 'Você deve concordar com os termos e condições.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      if (_view == _AuthView.signUp) {
        final fullName =
            '${_firstNameCtrl.text.trim()} ${_lastNameCtrl.text.trim()}'.trim();
        final response = await SupabaseService.signUp(
          email: _emailCtrl.text.trim(),
          password: _passwordCtrl.text,
          fullName: fullName,
          familyName: _familyNameCtrl.text.trim(),
        );
        if (response.session == null) {
          widget.onNeedsConfirmation(_emailCtrl.text.trim());
          return;
        }
      } else {
        await SupabaseService.signIn(
          email: _emailCtrl.text.trim(),
          password: _passwordCtrl.text,
        );
      }
      widget.onAuthenticated();
    } catch (err) {
      setState(() => _error = translateAuthError(err));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _submitGoogle() async {
    if (_view == _AuthView.signUp && !_agreeToTerms) {
      setState(() => _error = 'Você deve concordar com os termos e condições.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await SupabaseService.signInWithGoogle();
      widget.onAuthenticated();
    } catch (err) {
      setState(() => _error = translateAuthError(err));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DomusColors.background,
      body: SafeArea(
        child: _view == _AuthView.signIn
            ? _buildSignIn()
            : _buildSignUp(),
      ),
    );
  }

  // ─── Tela 2 · Entrar ────────────────────────────────────────────────────────

  Widget _buildSignIn() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 32, 24, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Logo com ícone + wordmark DOMUS
          // Nota: texto renderizado via Text nativo (não SVG <text>) porque
          // flutter_svg não suporta y="%", dominant-baseline nem @import de
          // fonte web — o auth-logo.svg (que embute o texto) desalinhava
          // só no app, mesmo fiel ao SVG usado no site.
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SvgPicture.asset(
                'assets/images/logo-icon.svg',
                height: 32,
              ),
              const SizedBox(width: 8),
              const Text(
                'DOMUS',
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontWeight: FontWeight.w700,
                  fontSize: 24,
                  letterSpacing: 2.4,
                  height: 1.0,
                  color: DomusColors.textPrimary,
                ),
              ),
            ],
          ),

          const SizedBox(height: 36),

          // Título
          const Text(
            'Entrar',
            style: TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.w600,
              color: DomusColors.textPrimary,
              height: 38 / 30,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Digite seu email e senha para entrar!',
            style: TextStyle(
              fontSize: 14,
              color: DomusColors.textSecondary,
              height: 20 / 14,
            ),
          ),
          const SizedBox(height: 28),

          // Botão Google
          GoogleButton(
            label: 'Entrar com Google',
            onPressed: _submitting ? null : _submitGoogle,
            enabled: SupabaseService.googleSignInAvailable,
            loading: _submitting,
          ),
          const SizedBox(height: 24),

          // Divisor
          const OrDivider(),
          const SizedBox(height: 24),

          // E-mail
          DomusTextField(
            label: 'Email',
            controller: _emailCtrl,
            hint: 'Digite seu email',
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: 20),

          // Senha
          DomusTextField(
            label: 'Senha',
            controller: _passwordCtrl,
            hint: 'Digite sua senha',
            obscureText: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 20),

          // Manter conectado + Esqueci a senha
          Row(
            children: [
              _RememberMeCheckbox(
                value: _rememberMe,
                onChanged: (v) => setState(() => _rememberMe = v),
              ),
              const Spacer(),
              GestureDetector(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const ForgotPasswordScreen()),
                ),
                child: const Text(
                  'Esqueceu a senha?',
                  style: TextStyle(fontSize: 13, color: DomusColors.amber),
                ),
              ),
            ],
          ),
          const SizedBox(height: 28),

          // Erro
          if (_error != null) ...[
            ErrorBanner(message: _error!),
            const SizedBox(height: 16),
          ],

          // Botão principal
          FilledButton(
            onPressed: _submitting ? null : _submit,
            child: _submitting
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: DomusColors.background,
                    ),
                  )
                : const Text('Entrar'),
          ),
          const SizedBox(height: 20),

          // Link cadastro
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text(
                'Não tem uma conta? ',
                style: TextStyle(fontSize: 14, color: DomusColors.textSecondary),
              ),
              GestureDetector(
                onTap: () => _switchView(_AuthView.signUp),
                child: const Text(
                  'Cadastrar',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: DomusColors.amber,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ─── Tela 3 · Criar conta ───────────────────────────────────────────────────

  Widget _buildSignUp() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Voltar
          BackToLoginButton(onPressed: () => _switchView(_AuthView.signIn)),
          const SizedBox(height: 24),

          // Título
          const Text(
            'Criar Conta',
            style: TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.w600,
              color: DomusColors.textPrimary,
              height: 38 / 30,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Preencha os dados para criar sua conta no Domus',
            style: TextStyle(
              fontSize: 14,
              color: DomusColors.textSecondary,
              height: 20 / 14,
            ),
          ),
          const SizedBox(height: 24),

          // Termos (checkbox + texto)
          _TermsCheckbox(
            value: _agreeToTerms,
            onChanged: (v) => setState(() => _agreeToTerms = v),
          ),
          const SizedBox(height: 16),

          // Botão Google
          GoogleButton(
            label: 'Cadastrar com Google',
            onPressed: (_submitting || !_agreeToTerms) ? null : _submitGoogle,
            enabled: SupabaseService.googleSignInAvailable && _agreeToTerms,
            loading: _submitting,
          ),
          if (!_agreeToTerms) ...[
            const SizedBox(height: 8),
            const Text(
              'Aceite os termos para liberar o cadastro.',
              style: TextStyle(fontSize: 12, color: DomusColors.textMuted),
            ),
          ],
          const SizedBox(height: 20),

          // Divisor
          const OrDivider(),
          const SizedBox(height: 20),

          // Nome + Sobrenome
          Row(
            children: [
              Expanded(
                child: DomusTextField(
                  label: 'Nome',
                  controller: _firstNameCtrl,
                  hint: 'Ana',
                  textInputAction: TextInputAction.next,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DomusTextField(
                  label: 'Sobrenome',
                  controller: _lastNameCtrl,
                  hint: 'Silva',
                  textInputAction: TextInputAction.next,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Nome da Família
          DomusTextField(
            label: 'Nome da Família',
            controller: _familyNameCtrl,
            hint: 'Ex: Família Silva',
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: 18),

          // E-mail
          DomusTextField(
            label: 'Email',
            controller: _emailCtrl,
            hint: 'Digite seu email',
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: 18),

          // Senha
          DomusTextField(
            label: 'Senha',
            controller: _passwordCtrl,
            hint: 'Digite sua senha',
            obscureText: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: 24),

          // Erro
          if (_error != null) ...[
            ErrorBanner(message: _error!),
            const SizedBox(height: 16),
          ],

          // Botão principal
          FilledButton(
            onPressed: _submitting ? null : _submit,
            child: _submitting
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: DomusColors.background,
                    ),
                  )
                : const Text('Criar conta'),
          ),
        ],
      ),
    );
  }
}

// ─── Widgets internos ─────────────────────────────────────────────────────────

class _RememberMeCheckbox extends StatelessWidget {
  const _RememberMeCheckbox({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => onChanged(!value),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              color: value ? DomusColors.amber : Colors.transparent,
              borderRadius: BorderRadius.circular(5),
              border: value
                  ? null
                  : Border.all(color: DomusColors.borderStrong),
            ),
            child: value
                ? const Icon(Icons.check, size: 14, color: DomusColors.background)
                : null,
          ),
          const SizedBox(width: 10),
          const Text(
            'Manter-me conectado',
            style: TextStyle(fontSize: 13, color: DomusColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _TermsCheckbox extends StatelessWidget {
  const _TermsCheckbox({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => onChanged(!value),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                color: value ? DomusColors.amber : Colors.transparent,
                borderRadius: BorderRadius.circular(5),
                border: value
                    ? null
                    : Border.all(color: DomusColors.borderStrong),
              ),
              child: value
                  ? const Icon(Icons.check, size: 14, color: DomusColors.background)
                  : null,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text.rich(
              TextSpan(
                text: 'Eu concordo com os ',
                style: const TextStyle(
                  fontSize: 13,
                  height: 20 / 13,
                  color: DomusColors.textSecondary,
                ),
                children: const [
                  TextSpan(
                    text: 'Termos de Uso',
                    style: TextStyle(color: DomusColors.amber),
                  ),
                  TextSpan(text: ' e a '),
                  TextSpan(
                    text: 'Política de Privacidade',
                    style: TextStyle(color: DomusColors.amber),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
