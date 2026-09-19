import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/supabase_service.dart';
import '../theme/domus_theme.dart';


/// Tela 4 do mockup — "Confirmar e-mail".
///
/// Exibida quando o signup retorna sem sessão
/// (`enable_confirmations=true` no Supabase).
class ConfirmEmailScreen extends StatelessWidget {
  const ConfirmEmailScreen({
    super.key,
    required this.email,
    required this.onBackToLogin,
  });

  final String email;
  final VoidCallback onBackToLogin;

  Future<void> _resend(BuildContext context) async {
    try {
      await SupabaseService.client.auth.resend(
        type: OtpType.email,
        email: email,
      );

      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Link reenviado — verifique seu e-mail.')),
      );
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não foi possível reenviar. Tente novamente.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DomusColors.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ─ Conteúdo central ─────────────────────────────────────────
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Ícone envelope
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: DomusColors.amberSubtle,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Icon(
                        Icons.mail_outline_rounded,
                        size: 30,
                        color: DomusColors.amber,
                      ),
                    ),
                    const SizedBox(height: 20),

                    const Text(
                      'Confirme seu e-mail',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w600,
                        color: DomusColors.textPrimary,
                        height: 34 / 26,
                      ),
                    ),
                    const SizedBox(height: 12),

                    Text.rich(
                      TextSpan(
                        text: 'Enviamos um link de confirmação pra ',
                        style: const TextStyle(
                          fontSize: 15,
                          height: 24 / 15,
                          color: DomusColors.textSecondary,
                        ),
                        children: [
                          TextSpan(
                            text: email,
                            style: const TextStyle(
                              color: DomusColors.textPrimary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const TextSpan(
                            text: '. Confirma por lá antes de entrar.',
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),

                    // Caixa de info
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 14),
                      decoration: BoxDecoration(
                        color: DomusColors.surface,
                        border: Border.all(color: DomusColors.border),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Row(
                        children: [
                          Icon(
                            Icons.info_outline_rounded,
                            size: 18,
                            color: DomusColors.indigo,
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Não recebeu? Confira a caixa de spam ou reenvie o link.',
                              style: TextStyle(
                                fontSize: 13,
                                height: 19 / 13,
                                color: DomusColors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // ─ Ações ────────────────────────────────────────────────────
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FilledButton(
                    onPressed: () => _resend(context),
                    child: const Text('Reenviar link'),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: onBackToLogin,
                    child: const Text('Voltar pro login'),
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
