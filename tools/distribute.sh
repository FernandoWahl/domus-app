#!/usr/bin/env bash
# Compila o APK de debug (arm64) e distribui pelo Firebase App Distribution.
#
# Uso (a partir de qualquer pasta):
#   tools/distribute.sh ["notas da versão"]
#
# Sem notas, usa o assunto do último commit. A versão do app (versionName+code)
# vem do `version:` do pubspec.yaml — suba antes de distribuir.
# Pré-requisitos: `firebase login` feito e App Distribution ativo no projeto.
# Variáveis opcionais: DISTRIBUTION_GROUP (padrão: testers).
set -euo pipefail

cd "$(dirname "$0")/.."

PROJECT="domus-8527f"
APP_ID="1:442733230314:android:efa04d0637147a69723f93"
GROUP="${DISTRIBUTION_GROUP:-testers}"
APK="build/app/outputs/flutter-apk/app-arm64-v8a-debug.apk"
NOTES="${1:-$(git log -1 --pretty=%s)}"

if ! command -v firebase >/dev/null 2>&1; then
  echo "Firebase CLI não encontrado (npm i -g firebase-tools / brew install firebase-cli)." >&2
  exit 1
fi

VERSION="$(grep -E '^version:' pubspec.yaml | awk '{print $2}')"
echo "Distribuindo Domus Android ${VERSION} para o grupo '${GROUP}'..."

flutter build apk --debug --split-per-abi

[ -f "$APK" ] || { echo "APK não encontrado: $APK" >&2; exit 1; }

firebase appdistribution:distribute "$APK" \
  --app "$APP_ID" \
  --project "$PROJECT" \
  --groups "$GROUP" \
  --release-notes "$NOTES"
