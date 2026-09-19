// Placeholder — o teste "counter" gerado pelo `flutter create` não se aplica
// mais (o app real é `DomusApp`/`ShellScreen`, ver lib/main.dart).
//
// Testar `DomusApp` de verdade precisa mockar `flutter_dotenv` (arquivo
// `.env` não existe no ambiente de teste por padrão) e o client do Supabase
// antes do `pumpWidget` — não foi feito neste esqueleto inicial. Próximo
// passo natural: extrair a inicialização de `main()` pra uma função testável
// que aceite valores injetados, e escrever testes de verdade pra
// `ShellScreen` (troca de aba, URL montada certa por `AppConfig.embeddedUrl`).

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('placeholder', () {
    expect(1 + 1, 2);
  });
}
