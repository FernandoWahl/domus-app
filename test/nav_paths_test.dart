import 'package:domus_mobile/utils/nav_paths.dart';
import 'package:flutter_test/flutter_test.dart';

const roots = [
  '/',
  '/transactions/statement',
  '/inventory/items',
  '/kitchen/recipes',
  '/shopping',
  '/streaming-codes',
  '/settings',
];

void main() {
  group('pathOfUrl', () {
    test('tira query, hash e barra final', () {
      expect(
        pathOfUrl('https://my.usedomus.app/kitchen/recipes/abc?embed=1#x'),
        '/kitchen/recipes/abc',
      );
      expect(pathOfUrl('https://my.usedomus.app/shopping/'), '/shopping');
      expect(pathOfUrl('https://my.usedomus.app/'), '/');
      expect(pathOfUrl('https://my.usedomus.app'), '/');
      expect(pathOfUrl(null), '');
      expect(pathOfUrl(''), '');
    });
  });

  group('isDeeperPath / parentRoot', () {
    test('filha de verdade, sem confundir prefixo de nome', () {
      expect(isDeeperPath('/kitchen/recipes/abc', '/kitchen/recipes'), isTrue);
      expect(isDeeperPath('/kitchen/recipes', '/kitchen/recipes'), isFalse);
      expect(isDeeperPath('/shoppingX', '/shopping'), isFalse);
      expect(isDeeperPath('/dashboard', '/'), isFalse);
    });

    test('raiz mais específica', () {
      expect(
        parentRoot('/kitchen/recipes/abc/edit', roots),
        '/kitchen/recipes',
      );
      expect(parentRoot('/settings/members', roots), '/settings');
      expect(parentRoot('/kitchen/recipes', roots), isNull);
      expect(parentRoot('/calendar', roots), isNull);
    });
  });

  group('titleForPath', () {
    test('receitas e rotas conhecidas', () {
      expect(titleForPath('/kitchen/recipes'), 'Cozinha');
      expect(titleForPath('/kitchen/recipes/new'), 'Nova receita');
      expect(titleForPath('/kitchen/recipes/8f1c-22/edit'), 'Editar receita');
      expect(titleForPath('/kitchen/recipes/8f1c-22'), 'Receita');
      expect(titleForPath('/shopping/abc'), 'Lista de compras');
      expect(titleForPath('/shopping'), 'Compras');
      expect(titleForPath('/qualquer/coisa'), 'coisa');
      expect(titleForPath('/'), 'Resumo');
    });
  });

  group('decideBack', () {
    BackDecision back(String web, String shell, int idx) => decideBack(
      webPath: web,
      shellPath: shell,
      roots: roots,
      selectedIndex: idx,
    );

    test('web foi mais fundo dentro da aba → histórico do web', () {
      expect(
        back('/kitchen/recipes/abc', '/kitchen/recipes', 4),
        const BackDecision(BackAction.webHistory),
      );
      expect(
        back('/kitchen/recipes/abc/edit', '/kitchen/recipes', 4),
        const BackDecision(BackAction.webHistory),
      );
      expect(
        back('/shopping/lista-1', '/shopping', 4),
        const BackDecision(BackAction.webHistory),
      );
    });

    test('tela filha aberta pelo nativo (Cato) → rota-raiz dela', () {
      expect(
        back('/kitchen/recipes/abc', '/kitchen/recipes/abc', 4),
        const BackDecision(BackAction.parentPath, '/kitchen/recipes'),
      );
      expect(
        back('/settings/members', '/settings/members', -1),
        const BackDecision(BackAction.parentPath, '/settings'),
      );
    });

    test('raiz de aba → Início; Início → sai', () {
      expect(
        back('/kitchen/recipes', '/kitchen/recipes', 4),
        const BackDecision(BackAction.firstTab),
      );
      expect(
        back('/dashboard', '/', 0),
        const BackDecision(BackAction.exitApp),
      );
    });

    test('redirect do web pra outra rota não vira histórico', () {
      // "/" redireciona pra "/dashboard": não é filha, não volta no web.
      expect(
        back('/dashboard', '/', 0),
        const BackDecision(BackAction.exitApp),
      );
      // Link do web pra outra seção: cai na regra da aba.
      expect(
        back('/shopping/abc', '/kitchen/recipes', 4),
        const BackDecision(BackAction.firstTab),
      );
      expect(
        back('', '/kitchen/recipes', 4),
        const BackDecision(BackAction.firstTab),
      );
    });
  });
}
