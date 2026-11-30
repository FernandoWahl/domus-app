// Regras puras de navegação do shell (WebView + abas nativas): título do
// header por rota, "dono" de uma rota filha e o que o voltar do Android faz.
// Sem Flutter/WebView aqui pra poder testar (test/nav_paths_test.dart).

/// Caminho de uma URL do WebView sem query/hash e sem barra final.
String pathOfUrl(String? url) {
  if (url == null || url.isEmpty) return '';
  final uri = Uri.tryParse(url);
  final path = uri?.path ?? '';
  if (path.length > 1 && path.endsWith('/')) {
    return path.substring(0, path.length - 1);
  }
  return path.isEmpty ? '/' : path;
}

/// `path` é uma tela filha de `base` (ex.: /kitchen/recipes/abc de
/// /kitchen/recipes). A raiz "/" não é pai de nada — senão tudo seria filho
/// do Início.
bool isDeeperPath(String path, String base) =>
    base != '/' && base.isNotEmpty && path.startsWith('$base/');

/// `path` é a própria rota ou uma tela filha dela.
bool ownsPath(String base, String path) =>
    path == base || isDeeperPath(path, base);

/// Rota-raiz (aba, sub-aba ou item do "Mais") mais específica que contém
/// `path`, ou null se nenhuma contém.
String? parentRoot(String path, Iterable<String> roots) {
  String? best;
  for (final root in roots) {
    if (isDeeperPath(path, root) &&
        (best == null || root.length > best.length)) {
      best = root;
    }
  }
  return best;
}

const _titles = {
  '/chat': 'Cato',
  '/calendar': 'Calendário',
  '/settings': 'Configurações',
  '/graphs': 'Gráficos',
  '/transactions/income': 'Receitas',
  '/transactions/expense': 'Despesas',
  '/transactions/transfer': 'Transferências',
  '/transactions/statement': 'Extrato',
  '/subscriptions': 'Assinaturas',
  '/planning/fixed-expenses': 'Gastos fixos',
  '/budgets': 'Orçamentos',
  '/goals': 'Objetivos',
  '/inventory/items': 'Estoque',
  '/inventory/catalogs': 'Cadastros',
  '/kitchen/recipes': 'Cozinha',
  '/kitchen/recipes/new': 'Nova receita',
  '/credit-cards': 'Cartões',
  '/credit-cards/installments': 'Parcelas',
  '/transactions/bank-feed': 'A conferir',
  '/transactions/receivables': 'A receber',
  '/transactions/payables': 'A pagar',
  '/shopping': 'Compras',
  '/streaming-codes': 'Streaming',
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

final _recipeEdit = RegExp(r'^/kitchen/recipes/[^/]+/edit$');
final _recipeDetail = RegExp(r'^/kitchen/recipes/[^/]+$');
final _shoppingList = RegExp(r'^/shopping/[^/]+$');

/// Título do header nativo pra uma rota do web.
String titleForPath(String path) {
  final known = _titles[path];
  if (known != null) return known;
  if (_recipeEdit.hasMatch(path)) return 'Editar receita';
  if (_recipeDetail.hasMatch(path)) return 'Receita';
  if (_shoppingList.hasMatch(path)) return 'Lista de compras';
  final segments = path.split('/').where((s) => s.isNotEmpty);
  return segments.isEmpty ? 'Resumo' : segments.last;
}

enum BackAction {
  /// A página web navegou por dentro (detalhe, edição…): history.back().
  webHistory,

  /// Abriu uma tela filha direto pelo nativo (ex.: link do Cato): volta pra
  /// rota-raiz dela ([BackDecision.path]).
  parentPath,

  /// Está numa aba que não é a primeira: vai pro Início.
  firstTab,

  /// Já no Início: deixa o app sair.
  exitApp,
}

class BackDecision {
  const BackDecision(this.action, [this.path]);

  final BackAction action;
  final String? path;

  @override
  bool operator ==(Object other) =>
      other is BackDecision && other.action == action && other.path == path;

  @override
  int get hashCode => Object.hash(action, path);

  @override
  String toString() => 'BackDecision($action, $path)';
}

/// O que o voltar do sistema faz quando não há modal web aberto.
///
/// - [webPath]: rota que o WebView mostra agora (pode ter mudado por
///   navegação interna do Vue Router, que o nativo não acompanha).
/// - [shellPath]: rota que o nativo mandou carregar (aba, sub-aba, item do
///   "Mais" ou link aberto pelo nativo).
/// - [roots]: todas as rotas de aba/sub-aba/"Mais".
/// - [selectedIndex]: aba acesa na barra (-1 = nenhuma).
BackDecision decideBack({
  required String webPath,
  required String shellPath,
  required Iterable<String> roots,
  required int selectedIndex,
}) {
  // Só volta no histórico do web quando ele foi mais fundo DENTRO da rota que
  // o nativo abriu. Outras diferenças (redirect do "/" pro "/dashboard", por
  // exemplo) voltariam pra tela anterior de outra aba.
  if (isDeeperPath(webPath, shellPath)) {
    return const BackDecision(BackAction.webHistory);
  }
  final parent = parentRoot(shellPath, roots);
  if (parent != null) return BackDecision(BackAction.parentPath, parent);
  if (selectedIndex != 0) return const BackDecision(BackAction.firstTab);
  return const BackDecision(BackAction.exitApp);
}
