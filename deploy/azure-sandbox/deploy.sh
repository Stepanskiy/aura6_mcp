#!/usr/bin/env bash
# Розгортання артефакту Аури 6 на ВМ пісочниці — та сама послідовність, що для
# dev/test/prod (03-доступ-і-розгортання.md, розділи 5.3–5.4):
# копіювання -> міграції під aura_migrator -> перемикання current -> перезапуск
# -> health check -> за невдачі відкат на попередній реліз.
#
# Запуск з комп'ютера розробника (Git Bash) або з конвеєра:
#   bash deploy/azure-sandbox/deploy.sh <aura-<версія>.tar.gz> <azureuser@fqdn>
#
# Вміст артефакту (контракт збірки):
#   VERSION            одна строка: версія, наприклад 0.3.0+a1b2c3d
#   api/               dist/server.js, package.json, node_modules (лише prod-залежності)
#   spa/               статичні файли SPA (index.html, assets/)
#   migrations/        NNNN_опис.sql — застосовуються один раз, за зростанням імені
set -euo pipefail

ARTIFACT="${1:?Вкажіть файл артефакту .tar.gz}"
HOST="${2:?Вкажіть ssh-адресу, наприклад azureuser@aura-sbx-ab12.westeurope.cloudapp.azure.com}"
[ -f "$ARTIFACT" ] || { echo "Немає файлу $ARTIFACT" >&2; exit 1; }

echo "== Копіювання артефакту на $HOST"
scp -q "$ARTIFACT" "$HOST:/tmp/aura-artifact.tar.gz"

echo "== Розгортання"
ssh "$HOST" 'sudo bash -s' <<'REMOTE'
set -euo pipefail
ART=/tmp/aura-artifact.tar.gz
RELEASES=/opt/aura/releases
CURRENT=/opt/aura/current
SQLCMD=/opt/mssql-tools18/bin/sqlcmd
KEEP=5

STAGE=$(mktemp -d)
tar -C "$STAGE" -xzf "$ART"
VER=$(tr -cd 'A-Za-z0-9._+-' < "$STAGE/VERSION")
[ -n "$VER" ] || { echo "Порожній VERSION в артефакті" >&2; exit 1; }
for d in api spa; do
  [ -d "$STAGE/$d" ] || { echo "В артефакті немає каталогу $d/" >&2; exit 1; }
done

REL="$RELEASES/$VER"
PREV=$(readlink -f "$CURRENT" || true)
if [ "$REL" = "$PREV" ]; then
  echo "Версія $VER уже поточна. Збільште VERSION." >&2
  exit 1
fi
rm -rf "$REL"
mv "$STAGE" "$REL"
chown -R root:root "$REL"
chmod -R u=rwX,go=rX "$REL"
echo "Реліз: $VER (попередній: ${PREV##*/})"

echo "-- Міграції БД під aura_migrator"
set -a; . /etc/aura/aura.env; set +a
export SQLCMDPASSWORD="$DB_MIGRATOR_PASSWORD"
q() { "$SQLCMD" -S "$DB_HOST,$DB_PORT" -U "$DB_MIGRATOR_USER" -d "$DB_NAME" -C -b -h -1 -W "$@"; }
q -Q "SET NOCOUNT ON; IF OBJECT_ID('dbo.schema_migrations') IS NULL
      CREATE TABLE dbo.schema_migrations (
        name nvarchar(200) NOT NULL PRIMARY KEY,
        release nvarchar(100) NOT NULL,
        applied_at datetime2 NOT NULL DEFAULT sysutcdatetime());"
if [ -d "$REL/migrations" ]; then
  for f in $(find "$REL/migrations" -maxdepth 1 -name '*.sql' | sort); do
    n=$(basename "$f")
    case "$n" in *[!A-Za-z0-9._-]*) echo "Недопустиме ім'я міграції: $n" >&2; exit 1;; esac
    applied=$(q -Q "SET NOCOUNT ON; SELECT COUNT(*) FROM dbo.schema_migrations WHERE name = N'$n'" | tr -d '[:space:]')
    if [ "$applied" = "0" ]; then
      echo "   $n"
      q -i "$f"
      q -Q "SET NOCOUNT ON; INSERT dbo.schema_migrations (name, release) VALUES (N'$n', N'$VER')"
    fi
  done
fi
unset SQLCMDPASSWORD

echo "-- Перемикання і перезапуск"
ln -sfn "$REL" "$CURRENT"
systemctl enable aura-api >/dev/null 2>&1
systemctl restart aura-api

ok=0
for _ in $(seq 1 30); do
  if curl -fsS http://127.0.0.1:3000/health >/dev/null 2>&1; then ok=1; break; fi
  sleep 1
done

if [ "$ok" != "1" ]; then
  echo "!! Health check не пройшов. Журнал служби:" >&2
  journalctl -u aura-api -n 40 --no-pager >&2 || true
  if [ -n "$PREV" ] && [ -d "$PREV" ]; then
    echo "!! Відкат на ${PREV##*/}" >&2
    ln -sfn "$PREV" "$CURRENT"
    systemctl restart aura-api || true
  fi
  exit 1
fi

echo "-- Прибирання: лишаємо $KEEP останніх релізів"
ls -1dt "$RELEASES"/*/ | sed 's:/$::' | tail -n +$((KEEP + 1)) | { grep -vxF "$(readlink -f "$CURRENT")" || true; } | xargs -r rm -rf
rm -f "$ART"
echo "== Розгорнуто $VER"
REMOTE
