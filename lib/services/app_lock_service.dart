import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Bloqueio do app por digital (ou PIN/padrão do aparelho como alternativa).
///
/// Com o bloqueio ligado, o app pede a biometria ao abrir e toda vez que a tela
/// do aparelho trava. O aviso de "tela travou" vem do Android pelo EventChannel
/// (MainActivity.kt) — o ciclo de vida do Flutter não distingue isso de trocar
/// de app, e trocar de app não deve pedir digital.
class AppLockService {
  AppLockService._();

  static const _prefKey = 'app_lock_enabled';
  static const _screenChannel = EventChannel('app.usedomus.domus/screen');
  static final _auth = LocalAuthentication();

  /// Estado atual do bloqueio, observável (o menu e o gate reagem a ele).
  static final ValueNotifier<bool> enabled = ValueNotifier<bool>(false);

  /// Lê a preferência salva. Chamar uma vez no boot.
  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      enabled.value = prefs.getBool(_prefKey) ?? false;
    } catch (_) {
      enabled.value = false;
    }
  }

  static Future<void> setEnabled(bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefKey, value);
    } catch (_) {
      // sem persistência a chave só vale nesta sessão
    }
    enabled.value = value;
  }

  /// O aparelho tem biometria ou bloqueio de tela configurado?
  static Future<bool> isSupported() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  /// Pede a digital (ou o PIN/padrão do aparelho). `false` em cancelamento,
  /// falha ou qualquer erro — quem chama decide o que fazer.
  static Future<bool> authenticate(String reason) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        // Se a tela travar com o prompt aberto, o prompt continua valendo.
        persistAcrossBackgrounding: true,
      );
    } catch (e) {
      debugPrint('Falha na autenticação biométrica: $e');
      return false;
    }
  }

  /// Emite quando a tela do aparelho apaga/trava.
  static Stream<void> get screenOff =>
      _screenChannel.receiveBroadcastStream().map((_) {});
}
