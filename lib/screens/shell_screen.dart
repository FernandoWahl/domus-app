import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../config/app_config.dart';
import '../services/header_service.dart';
import '../services/session_bridge.dart';
import '../services/supabase_service.dart';
import '../theme/domus_theme.dart';
import 'scanner_screen.dart';

// ─── Definição das abas ───────────────────────────────────────────────────────
//
// Espelha PRIMARY_DESTINATIONS de src/navigation/sections.ts (raiz do repo) —
// mesmos 5 destinos fixos que a sidebar/bottom-nav do web usam. Mudou lá,
// muda aqui. As sub-abas de cada destino (ex: Extrato/Receitas/Despesas de
// Lançamentos) não têm equivalente nativo — continuam só dentro da WebView,
// trocadas pelo seletor do próprio título da página (SectionTitleMenu.vue).

class _NavTab {
  const _NavTab({
    required this.label,
    required this.path,
    required this.icon,
    required this.selectedIcon,
  });

  final String label;
  final String path;
  final Widget icon;
  final Widget selectedIcon;
}

const _kTabs = [
  _NavTab(
    label: 'Início',
    path: '/',
    icon: _NavMaterialIcon(Icons.home_outlined, selected: false),
    selectedIcon: _NavMaterialIcon(Icons.home_rounded, selected: true),
  ),
  _NavTab(
    label: 'Lançamentos',
    path: '/transactions/statement',
    icon: _NavMaterialIcon(Icons.receipt_long_outlined, selected: false),
    selectedIcon: _NavMaterialIcon(Icons.receipt_long_rounded, selected: true),
  ),
  _NavTab(
    label: 'Contas',
    path: '/accounts',
    icon: _NavMaterialIcon(
      Icons.account_balance_wallet_outlined,
      selected: false,
    ),
    selectedIcon: _NavMaterialIcon(
      Icons.account_balance_wallet_rounded,
      selected: true,
    ),
  ),
  _NavTab(
    label: 'Planejar',
    path: '/budgets',
    icon: _NavMaterialIcon(Icons.savings_outlined, selected: false),
    selectedIcon: _NavMaterialIcon(Icons.savings_rounded, selected: true),
  ),
  _NavTab(
    label: 'Casa',
    path: '/inventory/items',
    icon: _NavMaterialIcon(Icons.kitchen_outlined, selected: false),
    selectedIcon: _NavMaterialIcon(Icons.kitchen_rounded, selected: true),
  ),
];

// Espelha MORE_DESTINATIONS de sections.ts — abre na folha "Mais" do
// hambúrguer em vez de uma tela cheia (era a MenuScreen antiga, removida:
// os ~20 itens achatados viravam confusos ao lado dos 5 da bottom nav).
class _MoreItem {
  const _MoreItem({
    required this.label,
    required this.path,
    required this.icon,
  });

  final String label;
  final String path;
  final IconData icon;
}

const _kMoreItems = [
  _MoreItem(label: 'Cato', path: '/chat', icon: Icons.forum_rounded),
  _MoreItem(
    label: 'Calendário',
    path: '/calendar',
    icon: Icons.calendar_month_outlined,
  ),
  _MoreItem(label: 'Gráficos', path: '/graphs', icon: Icons.show_chart_rounded),
  _MoreItem(
    label: 'Categorias, tags e regras',
    path: '/categories',
    icon: Icons.folder_outlined,
  ),
  _MoreItem(
    label: 'Localizações e marcas',
    path: '/inventory/catalogs',
    icon: Icons.place_outlined,
  ),
  _MoreItem(
    label: 'Configurações',
    path: '/settings',
    icon: Icons.settings_outlined,
  ),
];

/// Telas 6 e 8 do mockup:
/// - 6 · Shell: header nativo + WebView + bottom nav de 5 abas (pílula
///   flutuante) + folha "Mais" pro resto (aberta pelo hambúrguer do header)
/// - 8 · Estado offline quando o WebView falha em carregar
///
/// Recebe um [WebViewController] já autenticado (handoff feito em AppRoot).
class ShellScreen extends StatefulWidget {
  const ShellScreen({
    super.key,
    required this.controller,
    required this.onSignedOut,
  });

  final WebViewController controller;
  final VoidCallback onSignedOut;

  @override
  State<ShellScreen> createState() => _ShellScreenState();
}

class _ShellScreenState extends State<ShellScreen> {
  int _selectedIndex = 0;
  bool _offline = false;
  String _pageTitle = 'Resumo';
  // Path carregado no WebView — pode ser aba do bottom nav ou item do drawer
  // (ex: /settings/members). Usado pra marcar o item ativo no menu.
  String _currentPath = '/';

  String _avatarInitials = '';
  List<String> _avatarPhotoUrls = const [];
  bool _showBalances = true;
  int _unreadNotifications = 0;
  Map<String, dynamic>? _currentWorkspace;
  List<Map<String, dynamic>> _workspaces = const [];

  String get _workspaceName =>
      (_currentWorkspace?['name'] as String?)?.trim() ?? '';

  @override
  void initState() {
    super.initState();
    widget.controller.setNavigationDelegate(
      NavigationDelegate(
        onWebResourceError: (error) {
          if (mounted) setState(() => _offline = true);
        },
        onPageFinished: (_) {
          if (mounted) setState(() => _offline = false);
        },
      ),
    );
    // Ponte web→nativo — hoje só usada pelo scanner de item (câmera nunca
    // funcionou de verdade dentro da WebView, ver mobile/README.md). O botão
    // "Escanear" em Items.vue chama `window.DomusNative.postMessage(...)`
    // quando embed=1 em vez de navegar pra rota web do scanner.
    widget.controller.addJavaScriptChannel(
      'DomusNative',
      onMessageReceived: (message) =>
          _handleNativeBridgeMessage(message.message),
    );
    _bootstrapHeader();
  }

  void _handleNativeBridgeMessage(String raw) {
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      if (data['action'] == 'openScanner') _openScanner();
    } catch (_) {
      // mensagem malformada — ignora
    }
  }

  Future<void> _openScanner() async {
    final workspaceId = _currentWorkspace?['id'] as String?;
    if (workspaceId == null) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ScannerScreen(
          workspaceId: workspaceId,
          workspaceName: _workspaceName,
        ),
      ),
    );
    // Algo foi salvo (item/lote) — recarrega o path atual pra lista de
    // Itens (se estiver aberta atrás) refletir o estoque novo. Não usa
    // _navigateToPath aqui: ela delega pra _onTabTapped quando o path é de
    // uma aba, e esse método já sai de cara se `index == _selectedIndex`
    // (mesma aba) — exatamente o nosso caso (voltando pra Itens, que já
    // era a aba ativa), então o reload nunca acontecia de verdade.
    if (saved == true) {
      final tabIdx = _kTabs.indexWhere((t) => t.path == _currentPath);
      if (tabIdx >= 0) {
        await _navigateToTab(tabIdx);
      } else {
        _navigateToPath(_currentPath);
      }
    }
  }

  Future<void> _bootstrapHeader() async {
    _loadAvatarInitials();
    final showBalances = await HeaderService.loadShowBalances();
    final workspaces = await HeaderService.fetchWorkspaces();

    Map<String, dynamic>? active;
    try {
      final raw = await SessionBridge.readActiveWorkspaceRaw(widget.controller);
      active = HeaderService.parseActiveWorkspace(raw);
    } catch (_) {}

    var didInjectWorkspace = false;
    if (active != null && workspaces.any((w) => w['id'] == active!['id'])) {
      // ok — workspace do localStorage ainda é membro
    } else if (workspaces.isNotEmpty) {
      active = workspaces.first;
      await SessionBridge.injectActiveWorkspace(widget.controller, active);
      didInjectWorkspace = true;
    } else {
      active = null;
    }

    var unread = 0;
    final wsId = active?['id'] as String?;
    if (wsId != null) {
      unread = await HeaderService.unreadNotificationCount(wsId);
    }

    if (!mounted) return;
    setState(() {
      _showBalances = showBalances;
      _workspaces = workspaces;
      _currentWorkspace = active;
      _unreadNotifications = unread;
    });

    // Se o WebView já abriu sem activeWorkspace, reinjeta sessão+workspace
    // e recarrega pra o Pinia pegar o espaço certo.
    if (didInjectWorkspace) {
      await _reloadWebView();
    }
  }

  void _loadAvatarInitials() {
    final user = SupabaseService.currentSession?.user;
    final meta = user?.userMetadata ?? {};
    final fullName = (meta['full_name'] as String? ?? '').trim();

    String initials = '';
    if (fullName.isNotEmpty) {
      final parts = fullName.split(' ').where((p) => p.isNotEmpty).toList();
      if (parts.length >= 2) {
        initials = '${parts.first[0]}${parts.last[0]}'.toUpperCase();
      } else if (parts.isNotEmpty) {
        initials = parts.first
            .substring(0, parts.first.length.clamp(0, 2))
            .toUpperCase();
      }
    }
    _avatarInitials = initials.isNotEmpty
        ? initials
        : (user?.email?.substring(0, 2).toUpperCase() ?? 'EU');

    // Foto de verdade antes das iniciais — mesma prioridade do web
    // (UserAvatar.vue/useGravatar.ts): avatar do Google (vem no
    // user_metadata quando o login é OAuth) primeiro, Gravatar (hash do
    // e-mail, `d=404` faz o Gravatar responder 404 se não tem foto
    // customizada) depois. `_Avatar` tenta cada URL em ordem e só cai pras
    // iniciais se todas falharem (sem foto em nenhum dos dois).
    final googlePhoto =
        (meta['avatar_url'] as String?) ?? (meta['picture'] as String?);
    final email = user?.email?.trim().toLowerCase();
    String? gravatarUrl;
    if (email != null && email.isNotEmpty) {
      final hash = md5.convert(utf8.encode(email)).toString();
      gravatarUrl = 'https://www.gravatar.com/avatar/$hash?s=88&d=404';
    }
    _avatarPhotoUrls = [
      if (googlePhoto != null && googlePhoto.isNotEmpty) googlePhoto,
      ?gravatarUrl,
    ];
  }

  Future<void> _reloadWebView() async {
    await SessionBridge.injectSession(widget.controller);
    if (_currentWorkspace != null) {
      await SessionBridge.injectActiveWorkspace(
        widget.controller,
        _currentWorkspace!,
      );
    }
    await widget.controller.loadRequest(
      Uri.parse(AppConfig.embeddedUrl(_currentPath)),
    );
  }

  void _onTabTapped(int index) {
    if (_offline) setState(() => _offline = false);
    if (index == _selectedIndex && _currentPath == _kTabs[index].path) return;
    setState(() {
      _selectedIndex = index;
      _pageTitle = _kTabs[index].label;
      _currentPath = _kTabs[index].path;
    });
    _navigateToTab(index);
  }

  Future<void> _navigateToTab(int index) async {
    await SessionBridge.injectSession(widget.controller);
    if (_currentWorkspace != null) {
      await SessionBridge.injectActiveWorkspace(
        widget.controller,
        _currentWorkspace!,
      );
    }
    await widget.controller.loadRequest(
      Uri.parse(AppConfig.embeddedUrl(_kTabs[index].path)),
    );
  }

  Future<void> _retry() async {
    setState(() => _offline = false);
    await _navigateToTab(_selectedIndex);
  }

  Future<void> _openMoreSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: DomusColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Text(
                  'Mais',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: DomusColors.textPrimary,
                  ),
                ),
              ),
              ..._kMoreItems.map((item) {
                final selected = _currentPath == item.path;
                return ListTile(
                  leading: Icon(
                    item.icon,
                    color: selected
                        ? DomusColors.amber
                        : DomusColors.textSecondary,
                  ),
                  title: Text(
                    item.label,
                    style: TextStyle(
                      color: selected
                          ? DomusColors.amber
                          : DomusColors.textPrimary,
                      fontWeight: selected
                          ? FontWeight.w600
                          : FontWeight.normal,
                    ),
                  ),
                  trailing: const Icon(
                    Icons.chevron_right_rounded,
                    color: DomusColors.textVeryMuted,
                  ),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _navigateToPath(item.path);
                  },
                );
              }),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  void _navigateToPath(String path) {
    final tabIdx = _kTabs.indexWhere((t) => t.path == path);
    if (tabIdx >= 0) {
      _onTabTapped(tabIdx);
      return;
    }
    setState(() {
      _currentPath = path;
      _pageTitle = _titleForPath(path);
      _selectedIndex = -1;
    });
    SessionBridge.injectSession(widget.controller).then((_) async {
      if (_currentWorkspace != null) {
        await SessionBridge.injectActiveWorkspace(
          widget.controller,
          _currentWorkspace!,
        );
      }
      await widget.controller.loadRequest(
        Uri.parse(AppConfig.embeddedUrl(path)),
      );
    });
  }

  static String _titleForPath(String path) {
    const titles = {
      '/chat': 'Cato',
      '/calendar': 'Calendário',
      '/settings': 'Configurações',
      '/graphs': 'Gráficos',
      '/transactions/income': 'Receitas',
      '/transactions/expense': 'Despesas',
      '/transactions/transfer': 'Transferências',
      '/transactions/statement': 'Extrato',
      '/subscriptions': 'Assinaturas',
      '/budgets': 'Orçamentos',
      '/goals': 'Objetivos',
      '/inventory/items': 'Estoque',
      '/inventory/catalogs': 'Cadastros',
      '/categories': 'Categorias',
      '/tags': 'Tags',
      '/settings/institutions': 'Instituições',
      '/settings/user-profile': 'Perfil',
      '/settings/notifications': 'Notificações',
      '/settings/members': 'Membros',
      '/settings/my-spaces': 'Meus Espaços',
      '/settings/openrouter': 'Chave de IA',
      '/settings/telegram': 'Telegram',
      '/notifications': 'Notificações',
    };
    return titles[path] ?? path.split('/').where((s) => s.isNotEmpty).last;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DomusColors.background,
      body: SafeArea(
        child: Column(
          children: [
            // ─ Header nativo (tela 6) ──────────────────────────────────────
            _DomusHeader(
              pageTitle: _pageTitle,
              workspaceName: _workspaceName,
              avatarInitials: _avatarInitials,
              avatarPhotoUrls: _avatarPhotoUrls,
              showBalances: _showBalances,
              unreadCount: _unreadNotifications,
              onMenuTap: _openMoreSheet,
              onWorkspaceTap: _openWorkspacePicker,
              onBalanceTap: _toggleBalances,
              onNotificationsTap: _openNotifications,
              onAvatarTap: _openAvatarMenu,
            ),

            // ─ WebView (ou offline) com a bottom nav flutuando por cima,
            // não numa linha própria abaixo — a WebView ocupa a tela toda
            // até embaixo, a pílula fica sobreposta, translúcida (blur), pra
            // ela realmente "flutuar sobre o conteúdo" em vez de empurrá-lo.
            // A página web (html.embedded) já reserva padding-bottom pro
            // tamanho da pílula (ver --app-bottom-nav em main.css) pra nada
            // ficar escondido atrás dela.
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: _offline
                        ? _OfflineView(onRetry: _retry)
                        : WebViewWidget(controller: widget.controller),
                  ),
                  Positioned(
                    left: 14,
                    right: 14,
                    bottom: 14,
                    child: _DomusBottomNav(
                      selectedIndex: _selectedIndex,
                      onTabTapped: _onTabTapped,
                      offline: _offline,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _signOut() async {
    try {
      await SessionBridge.clearActiveWorkspace(widget.controller);
      await widget.controller.runJavaScript('localStorage.clear();');
    } catch (_) {}
    await SupabaseService.client.auth.signOut();
    if (mounted) widget.onSignedOut();
  }

  Future<void> _toggleBalances() async {
    try {
      final next = await HeaderService.toggleShowBalances(_showBalances);
      if (!mounted) return;
      setState(() => _showBalances = next);
      await SessionBridge.setShowBalances(widget.controller, next);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível alterar a visibilidade: $e')),
      );
    }
  }

  void _openNotifications() {
    _navigateToPath('/notifications');
  }

  Future<void> _openWorkspacePicker() async {
    if (_workspaces.isEmpty) {
      final list = await HeaderService.fetchWorkspaces();
      if (!mounted) return;
      setState(() => _workspaces = list);
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: DomusColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Text(
                  'Selecione um Espaço',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: DomusColors.textPrimary,
                  ),
                ),
              ),
              if (_workspaces.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Nenhum espaço encontrado.',
                    style: TextStyle(color: DomusColors.textSecondary),
                  ),
                )
              else
                ..._workspaces.map((ws) {
                  final selected = ws['id'] == _currentWorkspace?['id'];
                  return ListTile(
                    leading: Icon(
                      Icons.home_outlined,
                      color: selected
                          ? DomusColors.amber
                          : DomusColors.textSecondary,
                    ),
                    title: Text(
                      ws['name'] as String? ?? 'Espaço',
                      style: TextStyle(
                        color: selected
                            ? DomusColors.amber
                            : DomusColors.textPrimary,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.normal,
                      ),
                    ),
                    trailing: selected
                        ? const Icon(Icons.check, color: DomusColors.amber)
                        : null,
                    onTap: () {
                      Navigator.of(ctx).pop();
                      _selectWorkspace(ws);
                    },
                  );
                }),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  Future<void> _selectWorkspace(Map<String, dynamic> workspace) async {
    setState(() {
      _currentWorkspace = workspace;
      _currentPath = '/';
      _selectedIndex = 0;
      _pageTitle = 'Resumo';
    });
    await SessionBridge.injectActiveWorkspace(widget.controller, workspace);
    await SessionBridge.injectSession(widget.controller);
    await widget.controller.loadRequest(Uri.parse(AppConfig.embeddedUrl('/')));
    final wsId = workspace['id'] as String?;
    if (wsId != null) {
      final unread = await HeaderService.unreadNotificationCount(wsId);
      if (mounted) setState(() => _unreadNotifications = unread);
    }
  }

  Future<void> _openAvatarMenu() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: DomusColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        final email = SupabaseService.currentSession?.user.email ?? '';
        final name =
            (SupabaseService.currentSession?.user.userMetadata?['full_name']
                as String?) ??
            'Usuário';
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: _Avatar(
                  initials: _avatarInitials,
                  photoUrls: _avatarPhotoUrls,
                ),
                title: Text(
                  name,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: DomusColors.textPrimary,
                  ),
                ),
                subtitle: Text(
                  email,
                  style: const TextStyle(color: DomusColors.textMuted),
                ),
              ),
              const Divider(height: 1, color: DomusColors.border),
              ListTile(
                leading: const Icon(
                  Icons.account_circle_outlined,
                  color: DomusColors.textSecondary,
                ),
                title: const Text(
                  'Editar perfil',
                  style: TextStyle(color: DomusColors.textPrimary),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _navigateToPath('/settings/user-profile');
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.home_outlined,
                  color: DomusColors.textSecondary,
                ),
                title: const Text(
                  'Meus Espaços',
                  style: TextStyle(color: DomusColors.textPrimary),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _navigateToPath('/settings/my-spaces');
                },
              ),
              ListTile(
                leading: Icon(
                  _showBalances
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  color: DomusColors.textSecondary,
                ),
                title: Text(
                  _showBalances ? 'Ocultar saldos' : 'Exibir saldos',
                  style: const TextStyle(color: DomusColors.textPrimary),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _toggleBalances();
                },
              ),
              const Divider(height: 1, color: DomusColors.border),
              ListTile(
                leading: const Icon(
                  Icons.logout_rounded,
                  color: DomusColors.textSecondary,
                ),
                title: const Text(
                  'Sair',
                  style: TextStyle(color: DomusColors.textPrimary),
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _signOut();
                },
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }
}

// ─── Header nativo ────────────────────────────────────────────────────────────

class _DomusHeader extends StatelessWidget {
  const _DomusHeader({
    required this.pageTitle,
    required this.workspaceName,
    required this.avatarInitials,
    this.avatarPhotoUrls = const [],
    required this.showBalances,
    required this.unreadCount,
    required this.onMenuTap,
    required this.onWorkspaceTap,
    required this.onBalanceTap,
    required this.onNotificationsTap,
    required this.onAvatarTap,
  });

  final String pageTitle;
  final String workspaceName;
  final String avatarInitials;
  final List<String> avatarPhotoUrls;
  final bool showBalances;
  final int unreadCount;
  final VoidCallback onMenuTap;
  final VoidCallback onWorkspaceTap;
  final VoidCallback onBalanceTap;
  final VoidCallback onNotificationsTap;
  final VoidCallback onAvatarTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 56,
      decoration: const BoxDecoration(
        color: DomusColors.surface,
        border: Border(bottom: BorderSide(color: DomusColors.border)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: [
          _HeaderIconButton(
            onTap: onMenuTap,
            child: const Icon(
              Icons.menu_rounded,
              size: 22,
              color: DomusColors.textSecondary,
            ),
          ),

          Expanded(
            child: GestureDetector(
              onTap: onWorkspaceTap,
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (workspaceName.isNotEmpty)
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              workspaceName,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11,
                                letterSpacing: 0.06,
                                color: DomusColors.amber,
                              ),
                            ),
                          ),
                          const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 12,
                            color: DomusColors.amber,
                          ),
                        ],
                      )
                    else
                      const Text(
                        'Selecionar espaço',
                        style: TextStyle(
                          fontSize: 11,
                          color: DomusColors.amber,
                        ),
                      ),
                    Text(
                      pageTitle,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: DomusColors.textPrimary,
                        height: 22 / 17,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          _HeaderIconButton(
            onTap: onBalanceTap,
            child: Icon(
              showBalances
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
              size: 21,
              color: DomusColors.textSecondary,
            ),
          ),

          _HeaderIconButton(
            onTap: onNotificationsTap,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                const Icon(
                  Icons.notifications_outlined,
                  size: 21,
                  color: DomusColors.textSecondary,
                ),
                if (unreadCount > 0)
                  Positioned(
                    top: -4,
                    right: -4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      height: 16,
                      constraints: const BoxConstraints(minWidth: 16),
                      decoration: BoxDecoration(
                        color: DomusColors.error,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Center(
                        child: Text(
                          unreadCount > 99 ? '99+' : '$unreadCount',
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),

          const SizedBox(width: 4),
          GestureDetector(
            onTap: onAvatarTap,
            child: _Avatar(
              initials: avatarInitials,
              photoUrls: avatarPhotoUrls,
            ),
          ),
        ],
      ),
    );
  }
}

class _HeaderIconButton extends StatelessWidget {
  const _HeaderIconButton({required this.onTap, required this.child});

  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(width: 44, height: 44, child: Center(child: child)),
    );
  }
}

/// Avatar do usuário: tenta a foto do Google, depois o Gravatar (mesma
/// prioridade do `UserAvatar.vue` no web), e só cai nas iniciais se nenhuma
/// das duas responder com uma imagem de verdade. `photoUrls` já vem nessa
/// ordem de prioridade de `_ShellScreenState._loadAvatarInitials`.
class _Avatar extends StatefulWidget {
  const _Avatar({required this.initials, this.photoUrls = const []});

  final String initials;
  final List<String> photoUrls;

  @override
  State<_Avatar> createState() => _AvatarState();
}

class _AvatarState extends State<_Avatar> {
  int _candidateIndex = 0;

  @override
  void didUpdateWidget(covariant _Avatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.photoUrls != widget.photoUrls) _candidateIndex = 0;
  }

  @override
  Widget build(BuildContext context) {
    final photoUrl = _candidateIndex < widget.photoUrls.length
        ? widget.photoUrls[_candidateIndex]
        : null;
    return Container(
      width: 34,
      height: 34,
      decoration: const BoxDecoration(
        color: DomusColors.indigo,
        shape: BoxShape.circle,
      ),
      clipBehavior: Clip.antiAlias,
      child: photoUrl == null
          ? Center(
              child: Text(
                widget.initials,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            )
          : Image.network(
              photoUrl,
              key: ValueKey(photoUrl),
              width: 34,
              height: 34,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) {
                // Falhou (404 do Gravatar sem foto, URL do Google
                // expirada, etc.) — tenta a próxima da lista depois do
                // frame atual; se essa já era a última, cai nas iniciais.
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) setState(() => _candidateIndex++);
                });
                return Center(
                  child: Text(
                    widget.initials,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                );
              },
            ),
    );
  }
}

// ─── Bottom Navigation ────────────────────────────────────────────────────────

class _DomusBottomNav extends StatelessWidget {
  const _DomusBottomNav({
    required this.selectedIndex,
    required this.onTabTapped,
    this.offline = false,
  });

  final int selectedIndex;
  final void Function(int) onTabTapped;
  final bool offline;

  @override
  Widget build(BuildContext context) {
    // Pílula flutuando POR CIMA da WebView (posicionada via Stack pelo
    // chamador, não numa linha própria) — cor translúcida deixa o conteúdo
    // por trás aparecer de leve em vez de tapar com uma superfície opaca.
    // Sem BackdropFilter de propósito: blur não compõe de forma confiável
    // sobre PlatformView (WebView) no Android — a camada nativa do WebView
    // não entra no sample do blur do Flutter, podendo virar um retângulo
    // sólido/preto em vez de desfocar. Cor com alpha simples sempre funciona.
    return Opacity(
      opacity: offline ? 0.45 : 1.0,
      child: Container(
        height: 64,
        decoration: BoxDecoration(
          color: DomusColors.surface.withValues(alpha: 0.82),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          children: List.generate(_kTabs.length, (i) {
            final tab = _kTabs[i];
            final isSelected = i == selectedIndex;
            return Expanded(
              child: GestureDetector(
                onTap: () => onTabTapped(i),
                behavior: HitTestBehavior.opaque,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconTheme(
                      data: IconThemeData(
                        color: isSelected
                            ? DomusColors.amber
                            : DomusColors.textMuted,
                        size: 20,
                      ),
                      child: isSelected ? tab.selectedIcon : tab.icon,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      tab.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: isSelected
                            ? FontWeight.w600
                            : FontWeight.normal,
                        color: isSelected
                            ? DomusColors.amber
                            : DomusColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ),
      ),
    );
  }
}

// ─── Tela offline (tela 8) ────────────────────────────────────────────────────

class _OfflineView extends StatelessWidget {
  const _OfflineView({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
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
                Icons.wifi_off_rounded,
                size: 30,
                color: DomusColors.error,
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Sem conexão',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w600,
                color: DomusColors.textPrimary,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            const Text(
              'Não foi possível carregar o Domus. Verifique sua internet e tente de novo — sua sessão continua salva.',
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
    );
  }
}

// ─── Ícones do bottom nav ─────────────────────────────────────────────────────

class _NavMaterialIcon extends StatelessWidget {
  const _NavMaterialIcon(this.icon, {required this.selected});

  final IconData icon;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Icon(
      icon,
      size: 20,
      color: selected ? DomusColors.amber : DomusColors.textMuted,
    );
  }
}
