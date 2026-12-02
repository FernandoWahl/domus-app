# Domus Android

> O seu lar, organizado — no celular.

App Android do **[Domus](https://github.com/FernandoWahl/domus)**, feito em Flutter. Carrega o app web do Domus num WebView e põe em volta cabeçalho, navegação e login nativos, além do que só funciona bem no celular: o Cato, o scanner do estoque, a leitura das notificações do banco, o push e o bloqueio por digital.

## Documentação

Tudo sobre o app (como funciona, recursos nativos, como rodar, testar e distribuir) está na seção **[App Android](https://fernandowahl.github.io/domus/app/visao-geral)** da documentação do Domus.

- Projeto principal (app web, Supabase, edge functions): [FernandoWahl/domus](https://github.com/FernandoWahl/domus)
- Documentação completa: [fernandowahl.github.io/domus](https://fernandowahl.github.io/domus/)

## Rodando

```bash
cp .env.example .env   # preencha as variáveis
flutter pub get
flutter run
```

Variáveis e pré-requisitos em [Desenvolvimento e publicação](https://fernandowahl.github.io/domus/app/desenvolvimento).

## Licença

[PolyForm Noncommercial 1.0.0](LICENSE.md), a mesma do projeto principal: o uso não comercial é livre, e o uso comercial é exclusivo do autor.
