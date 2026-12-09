#!/usr/bin/env bash
# Розгортання артефакту Аури 6 у пісочницю варіанта Б: Azure App Service + Azure SQL Database.
# Та сама послідовність, що в deploy.sh для варіанта А: міграції -> розгортання -> health check.
#
# Запуск з комп'ютера розробника (Git Bash) після `az login` під користувачем,
# який є Entra-адміністратором сервера Azure SQL:
#   bash deploy/azure-sandbox/deploy-paas.sh <aura-<версія>.tar.gz> <resource-group> <web-app> <sql-server>
#
# Потрібні: az, go-sqlcmd (winget install sqlcmd), curl, tar; для zip — zip або Windows tar.exe.
# Контракт артефакту — той самий, що в deploy.sh (VERSION, api/, spa/, migrations/).
set -euo pipefail

ARTIFACT="${1:?Вкажіть файл артефакту .tar.gz}"
RG="${2:?Вкажіть resource group}"
APP="${3:?Вкажіть назву Web App}"
SQL="${4:?Вкажіть назву сервера Azure SQL (без .database.windows.net)}"
DB=aura
[ -f "$ARTIFACT" ] || { echo "Немає файлу $ARTIFACT" >&2; exit 1; }
sqlcmd --version >/dev/null 2>&1 || {
  echo "Потрібен go-sqlcmd (winget install sqlcmd). Старий ODBC sqlcmd не вміє входити через az login." >&2
  exit 1
}

# Windows-програмам (az, sqlcmd) шляхи передаються у форматі C:/..., незалежно від MSYS_NO_PATHCONV
winpath() { if command -v cygpath >/dev/null; then cygpath -m "$1"; else echo "$1"; fi; }

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
mkdir "$STAGE/content"
tar -C "$STAGE/content" -xzf "$ARTIFACT"
VER=$(tr -cd 'A-Za-z0-9._+-' < "$STAGE/content/VERSION")
[ -n "$VER" ] || { echo "Порожній VERSION в артефакті" >&2; exit 1; }
for d in api spa; do
  [ -d "$STAGE/content/$d" ] || { echo "В артефакті немає каталогу $d/" >&2; exit 1; }
done
echo "== Реліз $VER -> $APP"

echo "-- Міграції БД (Entra-автентифікація через az login)"
q() { sqlcmd -S "$SQL.database.windows.net" -d "$DB" --authentication-method ActiveDirectoryDefault -b -h -1 -W "$@"; }
q -Q "SET NOCOUNT ON; IF OBJECT_ID('dbo.schema_migrations') IS NULL
      CREATE TABLE dbo.schema_migrations (
        name nvarchar(200) NOT NULL PRIMARY KEY,
        release nvarchar(100) NOT NULL,
        applied_at datetime2 NOT NULL DEFAULT sysutcdatetime());"
if [ -d "$STAGE/content/migrations" ]; then
  for f in $(find "$STAGE/content/migrations" -maxdepth 1 -name '*.sql' | sort); do
    n=$(basename "$f")
    case "$n" in *[!A-Za-z0-9._-]*) echo "Недопустиме ім'я міграції: $n" >&2; exit 1;; esac
    applied=$(q -Q "SET NOCOUNT ON; SELECT COUNT(*) FROM dbo.schema_migrations WHERE name = N'$n'" | tr -d '[:space:]')
    if [ "$applied" = "0" ]; then
      echo "   $n"
      q -i "$(winpath "$f")"
      q -Q "SET NOCOUNT ON; INSERT dbo.schema_migrations (name, release) VALUES (N'$n', N'$VER')"
    fi
  done
fi

echo "-- Пакет для App Service"
ZIP="$STAGE/app.zip"
if command -v zip >/dev/null; then
  (cd "$STAGE/content" && zip -qr "$ZIP" VERSION api spa)
elif [ -x /c/Windows/System32/tar.exe ]; then
  # bsdtar з Windows створює zip з прямими слешами в іменах
  /c/Windows/System32/tar.exe -a -c -f "$(cygpath -w "$ZIP")" -C "$(cygpath -w "$STAGE/content")" VERSION api spa
else
  echo "Потрібен zip або Windows tar.exe" >&2
  exit 1
fi

echo "-- Розгортання"
az webapp deploy -g "$RG" -n "$APP" --src-path "$(winpath "$ZIP")" --type zip --restart true --only-show-errors

HOST=$(az webapp show -g "$RG" -n "$APP" --query defaultHostName -o tsv)
echo "-- Health check https://$HOST/health"
for _ in $(seq 1 60); do
  if curl -fsS "https://$HOST/health" >/dev/null 2>&1; then
    echo "== Розгорнуто $VER: https://$HOST"
    exit 0
  fi
  sleep 3
done
echo "!! Health check не пройшов. Журнал: az webapp log tail -g $RG -n $APP" >&2
echo "!! Відкат: запустіть цей скрипт з попереднім артефактом (міграції лише додають, тож база сумісна)" >&2
exit 1
