#!/usr/bin/env bash
# Пісочниця Аури 6 в Azure: одна ВМ Ubuntu 22.04 = Front end + Backend App/DB
# варіанта А (drafts/publicis/нарада-з-глобалом/для-клієнта/01-архітектура.md, розділи 3.1, 4).
#
#   nginx        — SPA з /opt/aura/current/spa, /config.json, /api/ -> 127.0.0.1:3000
#   aura-api     — Node.js 24 LTS (Fastify), реліз у /opt/aura/current/api
#   SQL Server   — 2022 Developer, лише 127.0.0.1:1433, SQL Server Agent увімкнено
#   Mailpit      — SMTP-заглушка 127.0.0.1:1025 (вихідний порт 25 в Azure заблоковано)
#
# Запуск на ВМ:  sudo bash setup-vm.sh <fqdn> <e-mail>
# Повторний запуск безпечний: паролі, база, конфіги і сертифікат не перестворюються.
#
# Змінні (необов'язково):
#   SQL_MEMORY_MB=5120              пам'ять SQL Server; для B2s (4 ГБ) — 2048
#   DB_COLLATION=Ukrainian_100_CI_AS  колація бази aura
set -euo pipefail

FQDN="${1:?Вкажіть FQDN, наприклад aura-sbx-ab12.westeurope.cloudapp.azure.com}"
EMAIL="${2:?Вкажіть e-mail для сповіщень Let’s Encrypt}"
SQL_MEMORY_MB="${SQL_MEMORY_MB:-5120}"
DB_COLLATION="${DB_COLLATION:-Ukrainian_100_CI_AS}"

ENV_DIR=/etc/aura
APP_ENV="$ENV_DIR/aura.env"            # секрети застосунку і міграцій (root:aura, 640)
SA_ENV="$ENV_DIR/sql-sa.env"           # пароль sa (лише root, 600)
SPA_CONFIG=/opt/aura/shared/spa-config.json   # публічний конфіг SPA, віддається як /config.json
SQLCMD=/opt/mssql-tools18/bin/sqlcmd

. /etc/os-release
if [ "$VERSION_ID" != "22.04" ]; then
  echo "Потрібна Ubuntu 22.04: на ній підтримується SQL Server 2022" >&2
  exit 1
fi
export DEBIAN_FRONTEND=noninteractive

echo "== Пакети ОС"
apt-get update
apt-get upgrade -y
apt-get install -y ca-certificates curl gnupg openssl nginx certbot python3-certbot-nginx

echo "== Службовий користувач aura і каталоги релізів"
id aura >/dev/null 2>&1 || useradd --system --home-dir /opt/aura --shell /usr/sbin/nologin aura
install -d -m 755 /opt/aura /opt/aura/releases /opt/aura/shared
if [ ! -e /opt/aura/current ]; then
  # Заглушка до першого розгортання
  install -d /opt/aura/releases/000-placeholder/spa
  echo '<!doctype html><meta charset="utf-8"><title>Aura 6 sandbox</title><p>Пісочниця Аури 6 працює. Реліз ще не розгорнуто.</p>' \
    > /opt/aura/releases/000-placeholder/spa/index.html
  ln -s /opt/aura/releases/000-placeholder /opt/aura/current
fi

echo "== Node.js 24 LTS"
if ! node --version 2>/dev/null | grep -q '^v24\.'; then
  curl -fsSL https://deb.nodesource.com/setup_24.x | bash -
  apt-get install -y nodejs
fi

echo "== Репозиторії Microsoft"
curl -fsSL https://packages.microsoft.com/keys/microsoft.asc | gpg --dearmor --yes -o /usr/share/keyrings/microsoft-prod.gpg
curl -fsSL https://packages.microsoft.com/keys/microsoft.asc > /etc/apt/trusted.gpg.d/microsoft.asc
curl -fsSL https://packages.microsoft.com/config/ubuntu/22.04/mssql-server-2022.list > /etc/apt/sources.list.d/mssql-server-2022.list
curl -fsSL https://packages.microsoft.com/config/ubuntu/22.04/prod.list > /etc/apt/sources.list.d/mssql-release.list
apt-get update

echo "== SQL Server 2022 і sqlcmd"
apt-get install -y mssql-server
ACCEPT_EULA=Y apt-get install -y mssql-tools18

echo "== Секрети (генеруються один раз)"
gen_pw() { echo "$(openssl rand -base64 30 | tr -dc 'A-Za-z0-9' | cut -c1-24)aA1"; }
install -d -m 750 -o root -g aura "$ENV_DIR"
if [ ! -f "$SA_ENV" ]; then
  ( umask 077; echo "MSSQL_SA_PASSWORD=$(gen_pw)" > "$SA_ENV" )
fi
if [ ! -f "$APP_ENV" ]; then
  cat > "$APP_ENV" <<EOF
NODE_ENV=production
AURA_ENV=sandbox
HOST=127.0.0.1
PORT=3000
PUBLIC_URL=https://$FQDN

# Застосунок: читання, запис, EXECUTE; без DDL і без права змінювати security policy
DB_HOST=127.0.0.1
DB_PORT=1433
DB_NAME=aura
DB_USER=aura_app
DB_PASSWORD=$(gen_pw)
# Міграції: db_owner, використовується лише скриптом розгортання
DB_MIGRATOR_USER=aura_migrator
DB_MIGRATOR_PASSWORD=$(gen_pw)

# Entra ID: заповнити після реєстрації застосунків (README, крок 7)
ENTRA_TENANT_ID=
ENTRA_API_CLIENT_ID=
ENTRA_API_AUDIENCE=

# Пошта: Mailpit на ВМ; лист видно в його веб-інтерфейсі (інструкція А, крок 10)
SMTP_HOST=127.0.0.1
SMTP_PORT=1025
SMTP_FROM=aura-sandbox@$FQDN
EOF
  chown root:aura "$APP_ENV"
  chmod 640 "$APP_ENV"
fi
if [ ! -f "$SPA_CONFIG" ]; then
  cat > "$SPA_CONFIG" <<EOF
{
  "environment": "sandbox",
  "tenantId": "",
  "clientId": "",
  "apiScope": "",
  "apiBaseUrl": "/api"
}
EOF
  chmod 644 "$SPA_CONFIG"
fi
set -a; . "$SA_ENV"; . "$APP_ENV"; set +a

echo "== Налаштування SQL Server: Developer, лише localhost, ліміт пам'яті, Agent"
if [ ! -f /var/opt/mssql/data/master.mdf ]; then
  MSSQL_PID=Developer MSSQL_SA_PASSWORD="$MSSQL_SA_PASSWORD" /opt/mssql/bin/mssql-conf -n setup accept-eula
fi
/opt/mssql/bin/mssql-conf set memory.memorylimitmb "$SQL_MEMORY_MB"
/opt/mssql/bin/mssql-conf set network.ipaddress 127.0.0.1
/opt/mssql/bin/mssql-conf set sqlagent.enabled true
systemctl enable mssql-server
systemctl restart mssql-server

for _ in $(seq 1 30); do
  "$SQLCMD" -S 127.0.0.1 -U sa -P "$MSSQL_SA_PASSWORD" -C -Q "SELECT 1" >/dev/null 2>&1 && break
  sleep 2
done

echo "== База aura і два логіни: aura_migrator (міграції) і aura_app (застосунок)"
SQL_FILE=$(mktemp)
chmod 600 "$SQL_FILE"
trap 'rm -f "$SQL_FILE"' EXIT
cat > "$SQL_FILE" <<EOF
IF DB_ID('aura') IS NULL CREATE DATABASE aura COLLATE $DB_COLLATION;
GO
IF SUSER_ID('aura_migrator') IS NULL
  CREATE LOGIN aura_migrator WITH PASSWORD = '$DB_MIGRATOR_PASSWORD', DEFAULT_DATABASE = aura;
IF SUSER_ID('aura_app') IS NULL
  CREATE LOGIN aura_app WITH PASSWORD = '$DB_PASSWORD', DEFAULT_DATABASE = aura;
GO
USE aura;
IF USER_ID('aura_migrator') IS NULL CREATE USER aura_migrator FOR LOGIN aura_migrator;
IF USER_ID('aura_app') IS NULL CREATE USER aura_app FOR LOGIN aura_app;
ALTER ROLE db_owner ADD MEMBER aura_migrator;
ALTER ROLE db_datareader ADD MEMBER aura_app;
ALTER ROLE db_datawriter ADD MEMBER aura_app;
GRANT EXECUTE TO aura_app;
GO
EOF
"$SQLCMD" -S 127.0.0.1 -U sa -P "$MSSQL_SA_PASSWORD" -C -b -i "$SQL_FILE"

echo "== Mailpit: SMTP 127.0.0.1:1025, веб-інтерфейс 127.0.0.1:8025"
if ! command -v mailpit >/dev/null; then
  curl -fsSL https://raw.githubusercontent.com/axllent/mailpit/develop/install.sh | bash
fi
cat > /etc/systemd/system/mailpit.service <<'EOF'
[Unit]
Description=Mailpit (SMTP-заглушка пісочниці)
After=network.target

[Service]
User=nobody
ExecStart=/usr/local/bin/mailpit --listen 127.0.0.1:8025 --smtp 127.0.0.1:1025
Restart=on-failure

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable --now mailpit

echo "== nginx: SPA, /config.json, /api/ -> 127.0.0.1:3000"
if [ ! -f /etc/nginx/sites-available/aura ]; then
  cat > /etc/nginx/sites-available/aura <<EOF
server {
    listen 80;
    server_name $FQDN;

    root /opt/aura/current/spa;
    index index.html;
    client_max_body_size 20m;   # імпорт Excel

    # Конфіг SPA для цього середовища: той самий артефакт працює в будь-якому середовищі
    location = /config.json {
        alias $SPA_CONFIG;
        add_header Cache-Control "no-cache";
    }

    location /api/ {
        proxy_pass http://127.0.0.1:3000;
        proxy_set_header Host \$host;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }

    location = /index.html {
        add_header Cache-Control "no-cache";
    }

    location / {
        try_files \$uri \$uri/ /index.html;
    }
}
EOF
fi
ln -sf /etc/nginx/sites-available/aura /etc/nginx/sites-enabled/aura
rm -f /etc/nginx/sites-enabled/default
nginx -t
systemctl reload nginx

echo "== HTTPS: сертифікат Let's Encrypt (MSAL вимагає https для redirect URI)"
certbot --nginx -d "$FQDN" -m "$EMAIL" --agree-tos --non-interactive --redirect

echo "== Служба aura-api (вмикає deploy.sh під час першого розгортання)"
cat > /etc/systemd/system/aura-api.service <<EOF
[Unit]
Description=Aura 6 API
After=network.target mssql-server.service

[Service]
User=aura
WorkingDirectory=/opt/aura/current/api
EnvironmentFile=$APP_ENV
ExecStart=/usr/bin/node /opt/aura/current/api/dist/server.js
Restart=on-failure
NoNewPrivileges=true
ProtectSystem=strict
ProtectHome=true
PrivateTmp=true

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload

echo
echo "== Готово"
echo "Сайт:       https://$FQDN"
echo "Node.js:    $(node --version)"
echo "SQL Server: $("$SQLCMD" -S 127.0.0.1 -U sa -P "$MSSQL_SA_PASSWORD" -C -h -1 -Q "SET NOCOUNT ON; SELECT CAST(SERVERPROPERTY('Edition') AS nvarchar(100))" | xargs)"
echo "Секрети:    sudo cat $APP_ENV $SA_ENV"
echo "Конфіг SPA: $SPA_CONFIG"
free -h
