# Domus Mobile (Flutter — shell Android)

App nativo que embrulha o Domus web (Vue) num WebView, com **header, menu e
login/cadastro construídos nativamente em Flutter** — a página web carregada
dentro do WebView esconde o próprio header/sidebar (ver `useEmbedded.ts` no
repo raiz) pra não duplicar, e nunca mostra tela de login própria (a sessão
chega pra ela já pronta, ver "Auth" abaixo).

Compila de verdade (`flutter build apk --debug` gera APK Android). Ver
[Limitações e próximos passos](#limitações-e-próximos-passos) pro que ainda
falta antes de publicar de verdade.

## Arquitetura

```
Flutter (nativo)                Vue (web, repositório domus)      
┌─────────────────────┐
│ AppBar (título)      │  ← nativo, muda por aba
├─────────────────────┤
│                      │
│   WebViewWidget      │  ← carrega https://.../<rota>?embed=1
│   (WebViewController)│     (AdminLayout.vue esconde header/sidebar
│                      │      quando embed=1, ver useEmbedded.ts)
│                      │
├─────────────────────┤
│ NavigationBar        │  ← nativo, troca a rota carregada no WebView
└─────────────────────┘
```

Um único `WebViewController` é reaproveitado entre as abas — trocar de aba
chama `loadRequest` com a URL nova. Ver comentário em
`lib/screens/shell_screen.dart` sobre a alternativa (WebView por aba, via
`IndexedStack`) se no futuro quiser preservar scroll/estado por aba.

## Auth: login/cadastro nativos, sessão compartilhada com o WebView

Login com Google **não funciona** dentro de WebView genérico — o Google
bloqueia esse fluxo (`disallowed_useragent`) desde 2016. Por isso login e
cadastro rodam **fora** do WebView, em `lib/screens/auth_screen.dart`
(campos espelham `Signin.vue`/`Signup.vue` do app web), usando o client
Supabase nativo (`lib/services/supabase_service.dart`) direto:

- E-mail/senha: `signInWithPassword`/`signUp` nativos.
- Google: pacote `google_sign_in` pega o `idToken` nativamente, depois
  `client.auth.signInWithIdToken(provider: OAuthProvider.google, ...)`.
- Cadastro sem e-mail confirmado (`enable_confirmations=true` no Supabase)
  cai em `ConfirmEmailScreen`, mesmo comportamento do `Signup.vue` web.

Depois de autenticado, `lib/services/session_bridge.dart` **injeta a sessão
no `localStorage` do WebView** (mesma chave que o supabase-js usa por
padrão, calculada em `AppConfig.supabaseStorageKey`) — o app web lê a sessão
de lá sozinho no boot e abre já logado, sem nenhuma tela de login dentro do
WebView. Precisa de 2 cargas (`handoffToWebView`): a primeira só pra existir
a origem certa (`localStorage` não existe antes disso), a segunda já lê a
sessão gravada — o usuário só vê um loading nativo entre as duas.

**Dev local (emulador):** o Flutter usa `SUPABASE_URL=http://10.0.2.2:54321`
enquanto o `.env.local` do Vue costuma ter `127.0.0.1`. Em modo `?embed=1`,
`src/lib/supabase.ts` reescreve esse loopback pro hostname da página
(`10.0.2.2` / IP LAN) — assim a chave do `localStorage` e as chamadas de
API batem com o que o nativo injeta. Sem isso o handoff “loga” no Flutter e
o WebView cai em `/signin`.

**Quem é dono do refresh token**: pra não pedir login toda vez que o app
abre, a sessão nativa persiste normalmente entre execuções
(`persistSession`/`autoRefreshToken` padrão do `supabase_flutter`) — e é ela
quem sempre renova, pra sempre. O supabase-js dentro do WebView **não tenta
renovar sozinho** (`src/lib/supabase.ts` no repo raiz passa
`autoRefreshToken: false` quando `?embed=1`) — evitando os dois lados
brigarem pelo mesmo `refresh_token` sob `enable_refresh_token_rotation`.
`ShellScreen._onTabTapped` reinjeta a sessão nativa mais atual a cada troca
de aba, então o WebView nunca fica com um token muito desatualizado.

### Setup do Google Sign-In (Android)

1. Reaproveita o client OAuth **"Web application"** já criado pro Supabase
   (`SUPABASE_AUTH_EXTERNAL_GOOGLE_CLIENT_ID`, ver `../INSTALL.md` seção 5).
2. Cria, no mesmo projeto do Google Cloud, um **segundo client tipo
   "Android"**: package `me.fwahl.domus` (ver
   `android/app/build.gradle.kts`) + SHA-1 do keystore (debug:
   `keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android -keypass android`;
   release usa outro keystore/SHA-1, separado).
3. **Não precisa de Firebase nem `google-services.json`** — `google_sign_in`
   no Android usa Credential Manager/Play Services direto, só precisa desse
   client Android registrado (package + SHA-1) no mesmo projeto do client
   Web.
4. Preenche `GOOGLE_WEB_CLIENT_ID` no `.env` com o Client ID do client
   **Web** (não o Android) — é ele que vira `serverClientId` no
   `google_sign_in`, dando ao `idToken` a audience que o Supabase espera.

Sem essa var preenchida, o botão "Entrar com Google" fica desabilitado — o
resto (e-mail/senha) funciona normal.

## Rodar

Pré-requisito: stack web já rodando (`supabase start` + `npm run dev` na
raiz do repo — ver `../INSTALL.md`).

```bash
cd mobile
cp .env.example .env   # preenche WEB_APP_BASE_URL / SUPABASE_URL / SUPABASE_ANON_KEY / GOOGLE_WEB_CLIENT_ID
flutter pub get
flutter run             # com emulador Android aberto ou device conectado
```

`.env` já vem com os defaults certos pra **emulador Android** contra o dev
local (`10.0.2.2` — é como o emulador enxerga o `localhost` da máquina
host; `domus.localhost` do `portless` não resolve de dentro do emulador).
Pra dispositivo físico na mesma rede, troca `WEB_APP_BASE_URL`/
`SUPABASE_URL` pelo IP local da máquina (`http://192.168.x.x:<porta>`).

Confere a porta real do `npm run dev` (varia por instância do `portless`)
antes de rodar — ver saída do próprio `npm run dev` na raiz do repo.

### Build de release (visão geral)

```bash
flutter build apk --release
```

Pra release de verdade: gerar keystore de assinatura própria (não usa o
debug keystore — e precisa registrar o SHA-1 desse keystore como um novo
client "Android" no Google, ver setup do Google Sign-In acima), apontar
`WEB_APP_BASE_URL`/`SUPABASE_URL` pro ambiente de produção (https), e trocar
ícone/nome do app (`android/app/src/main/res/mipmap-*`,
`AndroidManifest.xml` → `android:label`). Nada disso feito ainda neste
esqueleto.

## Abas (`lib/screens/shell_screen.dart`)

Mapeiam direto pras rotas do Vue Router (`src/router/index.ts` do repositório
`domus`) — pra
adicionar/trocar aba, só editar a lista `_tabs` com label/path/ícone.
Qualquer rota do app web funciona, incluindo as que abrem modal
(`/accounts/:id/edit` etc.) — o WebView renderiza igual ao navegador.

## Limitações e próximos passos

- **Alturas fixas assumindo header web.** Algumas telas do Vue calculam
  altura com `calc(100dvh - <header>px)`, assumindo o `AppHeader.vue`
  sempre presente. `Chat.vue` já foi ajustado pra usar `100dvh` cheio
  quando `embed=1` — outras telas com o mesmo padrão (se houver) podem
  precisar do mesmo ajuste conforme forem testadas dentro do WebView.
- **Reset de senha** continua um fluxo puramente web (`/reset-password`
  dentro do WebView) — decisão consciente, não tem o problema do Google
  (é fluxo de e-mail comum), não precisou virar nativo.
- **Notificações**: o web app usa Web Push (VAPID). Um app Flutter de
  verdade usaria FCM nativo — não portado aqui.
- **Deep link nas notificações/push** pra abrir a aba certa no Flutter (em
  vez de só dentro do WebView) não implementado.
- **Sign-out nativo**: não existe ainda um botão de logout que limpe a
  sessão nativa persistida (só o fluxo de login foi feito) — próximo passo
  óbvio, chamar `SupabaseService.client.auth.signOut()` e voltar pra
  `AuthScreen`.
- Ícone e splash screen ainda são o padrão do `flutter create` — trocar
  antes de qualquer publicação (label do app já é "Domus").

## Notificações do celular → A conferir

O app lê as notificações do aparelho (`BankNotificationListener`, um
`NotificationListenerService`) e manda para a edge function
`bank-notification-intake` só o texto das que trazem valor em R$ (compras, Pix,
boletos). O servidor interpreta (regras + IA de reserva) e grava como pendência
em Lançamentos › A conferir › "Notificações do celular", com a hora em que a
notificação chegou. Nada vira lançamento sozinho.

- **Ligar:** menu do avatar › "Ler notificações do celular". O app cria um token
  de aparelho (só o hash vai para `ingest_devices`) e abre a tela do Android para
  liberar o acesso às notificações.
- **Android 13+ com APK fora da Play:** se o Android não deixar liberar o acesso,
  abra Informações do app › menu ⋮ › "Permitir configurações restritas".
- **Economia de bateria:** em Xiaomi, Samsung etc. desligue a otimização de bateria
  para o Domus, senão o sistema encerra o serviço e as notificações param de chegar.
- **Fila offline:** o que não puder ser enviado fica no aparelho (até 200) e é
  reenviado quando o app abre ou o serviço reconecta.
- **Privacidade:** apps podem ser ignorados na própria tela; o texto cru é apagado
  90 dias depois da decisão; sair da conta ou desligar revoga o token.

## Distribuição (Firebase App Distribution)

Os APKs de debug não ficam mais nas Releases do GitHub: vão pelo Firebase App
Distribution (projeto `domus-8527f`, grupo `testers`). Os testadores recebem
e-mail e instalam pelo app "App Tester" ou pelo link do e-mail.

```bash
mobile/tools/distribute.sh "o que mudou"   # compila (arm64) e distribui
```

- Suba a `version:` do `pubspec.yaml` antes — o App Distribution mostra
  `versionName (versionCode)` do APK.
- Precisa de `firebase login` e do App Distribution ativo no console.
- Novo testador: `firebase appdistribution:testers:add --project domus-8527f --group-alias testers email@exemplo.com`.
