import 'package:flutter/material.dart';

import '../services/supabase_service.dart';
import '../theme/domus_theme.dart';
import '../widgets/domus_widgets.dart';

/// Tela 5 do mockup — "Recuperar Senha".
///
/// Pede o e-mail nativamente e dispara o reset via Supabase.
/// A definição da nova senha ocorre no WebView (/update-password),
/// conforme comentado no mockup.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _emailCtrl = TextEditingController();
  bool _submitting = false;
  bool _sent = false;
  String? _error;

  @override
  void dispose() {
    _emailCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final email = _emailCtrl.text.trim();
    if (email.isEmpty) {
      setState(() => _error = 'Informe seu e-mail.');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await SupabaseService.client.auth.resetPasswordForEmail(email);
      if (mounted) setState(() => _sent = true);
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Não foi possível enviar o link. Tente novamente.');
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DomusColors.background,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Voltar
              BackToLoginButton(onPressed: () => Navigator.of(context).pop()),
              const SizedBox(height: 32),

              // Título
              const Text(
                'Recuperar Senha',
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w600,
                  color: DomusColors.textPrimary,
                  height: 38 / 30,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Digite seu email para receber o link de recuperação',
                style: TextStyle(
                  fontSize: 14,
                  color: DomusColors.textSecondary,
                  height: 20 / 14,
                ),
              ),
              const SizedBox(height: 28),

              // Banner de sucesso
              if (_sent) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 14),
                  margin: const EdgeInsets.only(bottom: 24),
                  decoration: BoxDecoration(
                    color: DomusColors.successSubtle,
                    border: Border.all(
                        color: DomusColors.success.withAlpha(64)),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.check, color: DomusColors.success, size: 18),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Link enviado. Verifique seu e-mail.',
                          style: TextStyle(
                            fontSize: 13,
                            color: Color(0xFF6EE7B7), // emerald-300
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // Erro
              if (_error != null) ...[
                ErrorBanner(message: _error!),
                const SizedBox(height: 16),
              ],

              // Campo e-mail
              DomusTextField(
                label: 'Email',
                controller: _emailCtrl,
                hint: 'Digite seu email',
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 24),

              // Botão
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
                    : const Text('Enviar Link de Recuperação'),
              ),
              const SizedBox(height: 20),

              // Link voltar ao login
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text(
                    'Lembrou a senha? ',
                    style: TextStyle(
                        fontSize: 14, color: DomusColors.textSecondary),
                  ),
                  GestureDetector(
                    onTap: () => Navigator.of(context).pop(),
                    child: const Text(
                      'Entrar',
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
        ),
      ),
    );
  }
}
