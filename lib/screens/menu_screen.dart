import 'package:flutter/material.dart';

import '../config/app_config.dart';
import '../theme/domus_theme.dart';
import '../widgets/domus_widgets.dart';

/// Página de menu (substitui o Drawer) — full-screen pra ter liberdade de
/// layout. Aberta pelo hamburger do shell; ao escolher um item, fecha e
/// devolve o path pro ShellScreen carregar no WebView.
class MenuScreen extends StatelessWidget {
  const MenuScreen({
    super.key,
    required this.workspaceName,
    required this.selectedPath,
    required this.onNavigate,
    required this.onSignOut,
  });

  final String workspaceName;
  final String selectedPath;
  final void Function(String path) onNavigate;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DomusColors.background,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ─ App bar ─────────────────────────────────────────────────────
            Container(
              height: 56,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: const BoxDecoration(
                color: DomusColors.surface,
                border: Border(bottom: BorderSide(color: DomusColors.border)),
              ),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.arrow_back_rounded,
                        color: DomusColors.textSecondary),
                  ),
                  const DomusLogo(size: 26),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Menu',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            color: DomusColors.textPrimary,
                          ),
                        ),
                        if (workspaceName.isNotEmpty)
                          Text(
                            workspaceName,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: DomusColors.textMuted,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // ─ Itens ───────────────────────────────────────────────────────
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
                children: [
                  _MenuSection(label: 'VISÃO GERAL', items: [
                    _MenuItem(
                        label: 'Gráficos',
                        path: '/graphs',
                        icon: Icons.show_chart_rounded,
                        selectedPath: selectedPath,
                        onNavigate: onNavigate),
                  ]),
                  _MenuSection(label: 'FINANCEIRO', items: [
                    _MenuItem(
                        label: 'Receitas',
                        path: '/transactions/income',
                        icon: Icons.add_circle_outline_rounded,
                        selectedPath: selectedPath,
                        onNavigate: onNavigate),
                    _MenuItem(
                        label: 'Despesas',
                        path: '/transactions/expense',
                        icon: Icons.remove_circle_outline_rounded,
                        selectedPath: selectedPath,
                        onNavigate: onNavigate),
                    _MenuItem(
                        label: 'Transferências',
                        path: '/transactions/transfer',
                        icon: Icons.swap_horiz_rounded,
                        selectedPath: selectedPath,
                        onNavigate: onNavigate),
                    _MenuItem(
                        label: 'Extrato',
                        path: '/transactions/statement',
                        icon: Icons.description_outlined,
                        selectedPath: selectedPath,
                        onNavigate: onNavigate),
                  ]),
                  _MenuSection(label: 'PLANEJAMENTO', items: [
                    _MenuItem(
                        label: 'Assinaturas',
                        path: '/subscriptions',
                        icon: Icons.autorenew_rounded,
                        selectedPath: selectedPath,
                        onNavigate: onNavigate),
                    _MenuItem(
                        label: 'Orçamentos',
                        path: '/budgets',
                        icon: Icons.pie_chart_outline_rounded,
                        selectedPath: selectedPath,
                        onNavigate: onNavigate),
                    _MenuItem(
                        label: 'Objetivos',
                        path: '/goals',
                        icon: Icons.flag_outlined,
                        selectedPath: selectedPath,
                        onNavigate: onNavigate),
                  ]),
                  _MenuSection(label: 'ESTOQUE', items: [
                    _MenuItem(
                        label: 'Itens',
                        path: '/inventory/items',
                        icon: Icons.inventory_2_outlined,
                        selectedPath: selectedPath,
                        onNavigate: onNavigate),
                    _MenuItem(
                        label: 'Cadastros',
                        path: '/inventory/catalogs',
                        icon: Icons.assignment_outlined,
                        selectedPath: selectedPath,
                        onNavigate: onNavigate),
                  ]),
                  _MenuSection(label: 'GESTÃO', items: [
                    _MenuItem(
                        label: 'Categorias',
                        path: '/categories',
                        icon: Icons.folder_outlined,
                        selectedPath: selectedPath,
                        onNavigate: onNavigate),
                    _MenuItem(
                        label: 'Tags',
                        path: '/tags',
                        icon: Icons.label_outline_rounded,
                        selectedPath: selectedPath,
                        onNavigate: onNavigate),
                    _MenuItem(
                        label: 'Instituições',
                        path: '/settings/institutions',
                        icon: Icons.business_outlined,
                        selectedPath: selectedPath,
                        onNavigate: onNavigate),
                  ]),
                  _MenuSection(label: 'CONFIGURAÇÕES', items: [
                    _MenuItem(
                        label: 'Perfil do Usuário',
                        path: '/settings/user-profile',
                        icon: Icons.account_circle_outlined,
                        selectedPath: selectedPath,
                        onNavigate: onNavigate),
                    _MenuItem(
                        label: 'Notificações',
                        path: '/settings/notifications',
                        icon: Icons.notifications_outlined,
                        selectedPath: selectedPath,
                        onNavigate: onNavigate),
                    _MenuItem(
                        label: 'Membros',
                        path: '/settings/members',
                        icon: Icons.group_outlined,
                        selectedPath: selectedPath,
                        onNavigate: onNavigate),
                    _MenuItem(
                        label: 'Meus Espaços',
                        path: '/settings/my-spaces',
                        icon: Icons.home_outlined,
                        selectedPath: selectedPath,
                        onNavigate: onNavigate),
                    _MenuItem(
                        label: 'Chave de IA',
                        path: '/settings/openrouter',
                        icon: Icons.smart_toy_outlined,
                        selectedPath: selectedPath,
                        onNavigate: onNavigate),
                    _MenuItem(
                        label: 'Telegram',
                        path: '/settings/telegram',
                        icon: Icons.send_outlined,
                        selectedPath: selectedPath,
                        onNavigate: onNavigate),
                  ]),
                  const SizedBox(height: 16),
                ],
              ),
            ),

            // ─ Rodapé ──────────────────────────────────────────────────────
            Container(
              decoration: const BoxDecoration(
                color: DomusColors.surface,
                border: Border(top: BorderSide(color: DomusColors.border)),
              ),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: SafeArea(
                top: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    GestureDetector(
                      onTap: onSignOut,
                      child: Container(
                        height: 48,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: const Row(
                          children: [
                            Icon(Icons.logout_rounded,
                                size: 20, color: DomusColors.textSecondary),
                            SizedBox(width: 12),
                            Text(
                              'Sair',
                              style: TextStyle(
                                fontSize: 15,
                                color: DomusColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                      child: Text(
                        'v${AppConfig.appVersion}',
                        style: const TextStyle(
                            fontSize: 11, color: DomusColors.textVeryMuted),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuSection extends StatelessWidget {
  const _MenuSection({required this.label, required this.items});

  final String label;
  final List<Widget> items;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 11,
                letterSpacing: 0.14,
                fontWeight: FontWeight.w600,
                color: DomusColors.textVeryMuted,
              ),
            ),
          ),
          ...items,
        ],
      ),
    );
  }
}

class _MenuItem extends StatelessWidget {
  const _MenuItem({
    required this.label,
    required this.path,
    required this.icon,
    required this.selectedPath,
    required this.onNavigate,
  });

  final String label;
  final String path;
  final IconData icon;
  final String selectedPath;
  final void Function(String) onNavigate;

  bool get _isSelected => selectedPath == path;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: _isSelected ? DomusColors.amberSubtle : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: () => onNavigate(path),
          borderRadius: BorderRadius.circular(10),
          child: Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 20,
                  color: _isSelected
                      ? DomusColors.amber
                      : DomusColors.textSecondary,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight:
                          _isSelected ? FontWeight.w600 : FontWeight.normal,
                      color: _isSelected
                          ? DomusColors.amber
                          : DomusColors.textPrimary,
                    ),
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: _isSelected
                      ? DomusColors.amber
                      : DomusColors.textVeryMuted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
