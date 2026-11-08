import 'package:domus_mobile/services/cato_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('lê o bloco "recipes" e ignora os outros tipos', () {
    final block = CatoRecipesBlock.fromUiBlocks([
      {'type': 'card', 'title': 'x', 'items': []},
      {
        'type': 'recipes',
        'total': 3,
        'recipes': [
          {
            'id': 'r1',
            'title': 'Frango xadrez',
            'meta': '5 de 5 · Frango · 35 min',
            'cooked': 'feita 4x',
            'tags': ['Chinesa'],
            'path': '/kitchen/recipes/r1',
          },
          {'id': 'r2', 'title': 'Bobó', 'path': '/kitchen/recipes/r2'},
        ],
      },
    ]);
    expect(block, isNotNull);
    expect(block!.total, 3);
    expect(block.recipes.map((r) => r.title), ['Frango xadrez', 'Bobó']);
    expect(block.recipes[1].meta, '');
    expect(block.recipes[0].path, '/kitchen/recipes/r1');
  });

  test('só aceita caminho de receita', () {
    final block = CatoRecipesBlock.fromUiBlocks([
      {
        'type': 'recipes',
        'total': 2,
        'recipes': [
          {'id': 'a', 'title': 'Ok', 'path': '/kitchen/recipes/a'},
          {'id': 'b', 'title': 'Fora', 'path': '/settings/members'},
          {'id': 'c', 'title': 'Externo', 'path': 'https://evil.example/x'},
        ],
      },
    ]);
    expect(block!.recipes.map((r) => r.id), ['a']);
  });

  test('vazio, nulo ou formato errado → null', () {
    expect(CatoRecipesBlock.fromUiBlocks(null), isNull);
    expect(CatoRecipesBlock.fromUiBlocks('lixo'), isNull);
    expect(CatoRecipesBlock.fromUiBlocks([]), isNull);
    expect(
      CatoRecipesBlock.fromUiBlocks([
        {'type': 'recipes', 'recipes': 'x'},
      ]),
      isNull,
    );
  });

  test('histórico também traz as receitas (ui_blocks)', () {
    final m = CatoMessage.fromHistoryJson({
      'id': 'm1',
      'content': 'Achei estas:',
      'is_user': false,
      'ui_blocks': [
        {
          'type': 'recipes',
          'total': 1,
          'recipes': [
            {'id': 'r1', 'title': 'Panqueca', 'path': '/kitchen/recipes/r1'},
          ],
        },
      ],
    });
    expect(m.recipes!.recipes.single.title, 'Panqueca');
  });
}
