import 'dart:async';

import 'package:flutter/material.dart';

import '../services/app_lock_service.dart';
import '../theme/domus_theme.dart';

/// Cobre o app inteiro com a tela de bloqueio enquanto ele estiver travado.
/// Fica acima do Navigator (MaterialApp.builder), então esconde também as
/// telas empilhadas e os diálogos.
///
/// Trava ao abrir o app e quando a tela do aparelho trava, desde que o
/// bloqueio esteja ligado. Pede a digital sozinho uma vez por trava; se o
/// usuário cancelar, fica o botão "Desbloquear".
class AppLockGate extends StatefulWidget {
  const AppLockGate({super.key, required this.child});

  final Widget child;

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  StreamSubscription<void>? _screenSub;

  bool _ready = false;
  bool _locked = false;
  bool _prompting = false;

  /// Já pediu a digital automaticamente nesta trava? Evita laço de prompts
  /// quando o usuário cancela (o prompt ao fechar dispara `resumed`).
  bool _autoPrompted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppLockService.enabled.addListener(_onEnabledChanged);
    _screenSub = AppLockService.screenOff.listen(
      (_) => _lock(),
      onError: (_) {}, // canal indisponível (ex.: iOS) — só trava ao abrir
    );
    _boot();
  }

  Future<void> _boot() async {
    await AppLockService.load();
    if (!mounted) return;
    setState(() => _ready = true);
    if (AppLockService.enabled.value) _lock();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AppLockService.enabled.removeListener(_onEnabledChanged);
    _screenSub?.cancel();
    super.dispose();
  }

  void _onEnabledChanged() {
    // Desligou o bloqueio: nada a proteger, solta a tela.
    if (!AppLockService.enabled.value && _locked && mounted) {
      setState(() => _locked = false);
    }
  }

  void _lock() {
    if (!AppLockService.enabled.value || !mounted) return;
    setState(() {
      _locked = true;
      _autoPrompted = false;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _locked &&
        !_autoPrompted &&
        !_prompting) {
      _unlock();
    }
  }

  Future<void> _unlock() async {
    if (_prompting || !mounted) return;
    setState(() {
      _prompting = true;
      _autoPrompted = true;
    });
    final ok = await AppLockService.authenticate('Desbloqueie o Domus');
    if (!mounted) return;
    setState(() {
      _prompting = false;
      if (ok) _locked = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    // Antes de ler a preferência não dá pra saber se deve travar: segura o
    // app coberto por um instante em vez de piscar o conteúdo.
    final cover = !_ready || _locked;
    return Stack(
      children: [
        widget.child,
        if (cover)
          Positioned.fill(
            child: _LockScreen(
              loading: !_ready,
              busy: _prompting,
              onUnlock: _unlock,
            ),
          ),
      ],
    );
  }
}

class _LockScreen extends StatelessWidget {
  const _LockScreen({
    required this.loading,
    required this.busy,
    required this.onUnlock,
  });

  final bool loading;
  final bool busy;
  final VoidCallback onUnlock;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: DomusColors.background,
      child: SafeArea(
        child: Center(
          child: loading
              ? const SizedBox.shrink()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 72,
                      height: 72,
                      decoration: const BoxDecoration(
                        color: DomusColors.amberSubtle,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.fingerprint,
                        size: 40,
                        color: DomusColors.amber,
                      ),
                    ),
                    const SizedBox(height: 20),
                    const Text(
                      'Domus bloqueado',
                      style: TextStyle(
                        color: DomusColors.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Use sua digital para continuar',
                      style: TextStyle(color: DomusColors.textSecondary),
                    ),
                    const SizedBox(height: 24),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: DomusColors.amber,
                        foregroundColor: DomusColors.background,
                      ),
                      onPressed: busy ? null : onUnlock,
                      icon: const Icon(Icons.lock_open_rounded),
                      label: const Text('Desbloquear'),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
