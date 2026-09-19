import 'package:supabase_flutter/supabase_flutter.dart';

// Mesma tabela de `src/composables/useSupabaseErrors.ts` (repo raiz) —
// tradução mecânica código/mensagem → texto pt-BR. Mantém as duas em sync se
// alguma mudar; não há import cross-plataforma possível aqui (Dart/TS).
const Map<String, String> _errorMessages = {
  'anonymous_provider_disabled': 'Login anônimo está desabilitado.',
  'bad_code_verifier': 'Erro de verificação de código. Tente novamente.',
  'bad_json': 'Dados inválidos enviados.',
  'bad_jwt': 'Token de autenticação inválido.',
  'bad_oauth_callback': 'Erro no callback do OAuth.',
  'bad_oauth_state': 'Estado OAuth inválido.',
  'captcha_failed': 'Verificação CAPTCHA falhou.',
  'conflict': 'Conflito de dados. Tente novamente.',
  'email_address_invalid': 'Endereço de email inválido.',
  'email_address_not_authorized': 'Email não autorizado para envio.',
  'email_conflict_identity_not_deletable': 'Não é possível desvincular esta identidade.',
  'email_exists': 'Este email já está cadastrado.',
  'email_not_confirmed': 'Email não confirmado. Verifique sua caixa de entrada.',
  'email_provider_disabled': 'Cadastro por email está desabilitado.',
  'flow_state_expired': 'Sessão expirada. Faça login novamente.',
  'flow_state_not_found': 'Sessão não encontrada. Faça login novamente.',
  'identity_already_exists': 'Identidade já existe.',
  'identity_not_found': 'Identidade não encontrada.',
  'insufficient_aal': 'Nível de autenticação insuficiente.',
  'invalid_credentials': 'Credenciais inválidas.',
  'invite_not_found': 'Convite expirado ou já utilizado.',
  'manual_linking_disabled': 'Vinculação manual desabilitada.',
  'mfa_verification_failed': 'Verificação MFA falhou. Código incorreto.',
  'no_authorization': 'Autorização necessária.',
  'not_admin': 'Acesso de administrador necessário.',
  'oauth_provider_not_supported': 'Provedor OAuth não suportado.',
  'otp_disabled': 'Login por código está desabilitado.',
  'otp_expired': 'Código expirado. Solicite um novo.',
  'over_email_send_rate_limit': 'Muitos emails enviados. Aguarde antes de tentar novamente.',
  'over_request_rate_limit': 'Muitas tentativas. Aguarde alguns minutos.',
  'phone_exists': 'Este telefone já está cadastrado.',
  'phone_not_confirmed': 'Telefone não confirmado.',
  'provider_disabled': 'Provedor desabilitado.',
  'reauthentication_needed': 'Reautenticação necessária para alterar senha.',
  'refresh_token_already_used': 'Token de atualização já foi usado.',
  'refresh_token_not_found': 'Sessão não encontrada.',
  'request_timeout': 'Tempo limite da requisição. Tente novamente.',
  'same_password': 'A nova senha deve ser diferente da atual.',
  'session_expired': 'Sessão expirada. Faça login novamente.',
  'session_not_found': 'Sessão não encontrada.',
  'signup_disabled': 'Cadastro de novas contas está desabilitado.',
  'unexpected_failure': 'Erro inesperado. Tente novamente.',
  'user_already_exists': 'Usuário já existe.',
  'user_banned': 'Usuário banido temporariamente.',
  'user_not_found': 'Usuário não encontrado.',
  'validation_failed': 'Dados fornecidos são inválidos.',
  'weak_password': 'Senha muito fraca. Use uma senha mais forte.',
  // Mensagens literais (mesma lista de useSupabaseErrors.ts)
  'Password should be at least 6 characters': 'A senha deve ter pelo menos 6 caracteres.',
  'Invalid login credentials': 'Email ou senha incorretos.',
  'Email not confirmed': 'Email não confirmado. Verifique sua caixa de entrada.',
  'User not found': 'Usuário não encontrado.',
  'Invalid email': 'Email inválido.',
  'Password is too weak': 'Senha muito fraca.',
  'Signup is disabled': 'Cadastro está desabilitado.',
};

/// Traduz um erro do Supabase Auth pra pt-BR, mesmo critério de
/// `useSupabaseErrors.ts`: tenta pelo `code` do `AuthException`, depois pela
/// `message` literal, senão devolve a mensagem original.
String translateAuthError(Object error) {
  if (error is AuthException) {
    final byCode = error.code != null ? _errorMessages[error.code] : null;
    if (byCode != null) return byCode;
    final byMessage = _errorMessages[error.message];
    if (byMessage != null) return byMessage;
    return error.message;
  }
  return error.toString();
}
