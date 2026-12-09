# 02. Пісочниця, варіант Б: App Service + Azure SQL

Це варіант Б з [01-архітектура, розділи 3.2 і 17](../нарада-з-глобалом/для-клієнта/01-архітектура.md) у мінімальній конфігурації. Серверів, на які треба входити, немає, як і паролів між застосунком і базою: застосунок підключається до Azure SQL від імені своєї Managed Identity. Розгортання — [deploy-paas.sh](../../../deploy/azure-sandbox/deploy-paas.sh).

```
Браузер (SPA: React, Fluent UI, MSAL)
   │ вхід: Entra ID пісочниці
   │ HTTPS/443 + токен доступу
   ▼
App Service B1 (Linux, Node.js 24 LTS): app-aura-sbx-<sfx>.azurewebsites.net
   Aura API (Fastify): /api/*, /health, /config.json, статичні файли SPA
   System-assigned Managed Identity
   │ TLS, Entra-автентифікація (без паролів)
   ▼
Azure SQL Database: сервер sql-aura-sbx-<sfx>, база aura
   безкоштовна пропозиція, Serverless з автопаузою; RLS, temporal, ledger, TDE
   лише Entra-автентифікація; брандмауер: служби Azure і IP команди
```

**Перед початком** виконайте [00-спільні-кроки](00-спільні-кроки.md), кроки 1–3: тенант, інструменти (включно з go-sqlcmd), загальні змінні.

## Крок 1. Змінні варіанта

```bash
RG=rg-aura-sandbox-b
PLAN=asp-aura-sbx
APP=app-aura-sbx-$SFX                    # ім'я глобально унікальне
SQL=sql-aura-sbx-$SFX                    # ім'я глобально унікальне
DB=aura
ME_UPN=$(az ad signed-in-user show --query userPrincipalName -o tsv)
ME_OID=$(az ad signed-in-user show --query id -o tsv)
export MSYS_NO_PATHCONV=1                # щоб Git Bash не переробляв /home/... в аргументах az на шлях Windows
```

## Крок 2. Azure SQL

```bash
az group create -n $RG -l $LOC

# Сервер лише з Entra-автентифікацією; адміністратор — ви
az sql server create -g $RG -n $SQL -l $LOC \
  --enable-ad-only-auth \
  --external-admin-principal-type User \
  --external-admin-name $ME_UPN --external-admin-sid $ME_OID

# Брандмауер: служби Azure (App Service) і ваша IP
az sql server firewall-rule create -g $RG -s $SQL -n AllowAzureServices \
  --start-ip-address 0.0.0.0 --end-ip-address 0.0.0.0
az sql server firewall-rule create -g $RG -s $SQL -n dev-$SFX-me \
  --start-ip-address $MYIP --end-ip-address $MYIP

# База за безкоштовною пропозицією: Serverless, автопауза, коли вичерпано безкоштовний ліміт
az sql db create -g $RG -s $SQL -n $DB \
  --edition GeneralPurpose --compute-model Serverless --family Gen5 --capacity 2 \
  --use-free-limit --free-limit-exhaustion-behavior AutoPause \
  --backup-storage-redundancy Local \
  --collation Ukrainian_100_CI_AS
```

- **Безкоштовна пропозиція:** до 10 баз на підписку, 100 000 vCore-секунд і 32 ГБ на базу щомісяця. Коли ліміт вичерпано, база ставиться на паузу до наступного місяця й нічого не коштує.
- **Колація** `Ukrainian_100_CI_AS` така сама, як у варіанті А.
- **Правило `AllowAzureServices`** пропускає з'єднання з будь-якої служби Azure, зокрема чужої. Це допустимо, бо вхід можливий лише через Entra цього тенанта. У замовника натомість буде Private Endpoint (01, розділ 17.3).
- **Перший запит після автопаузи** чекає ~1 хвилину, поки база прокидається.

## Крок 3. App Service

```bash
az appservice plan create -g $RG -n $PLAN -l $LOC --is-linux --sku B1

az webapp list-runtimes --os linux -o tsv | grep -i node     # має бути NODE:24-lts

az webapp create -g $RG -p $PLAN -n $APP --runtime "NODE:24-lts" --assign-identity '[system]'

az webapp update -g $RG -n $APP --https-only true
az webapp config set -g $RG -n $APP \
  --always-on true --ftps-state Disabled --min-tls-version 1.2 \
  --startup-file "node api/dist/server.js" \
  --generic-configurations '{"healthCheckPath": "/health"}'

az webapp config appsettings set -g $RG -n $APP --settings \
  NODE_ENV=production AURA_ENV=sandbox-b HOST=0.0.0.0 \
  SCM_DO_BUILD_DURING_DEPLOYMENT=false \
  SPA_DIR=/home/site/wwwroot/spa \
  DB_HOST=$SQL.database.windows.net DB_PORT=1433 DB_NAME=$DB DB_AUTH=managed-identity

HOST=$(az webapp show -g $RG -n $APP --query defaultHostName -o tsv)
echo $HOST
```

- `PORT` задає сама платформа (8080), API має його слухати.
- `SCM_DO_BUILD_DURING_DEPLOYMENT=false`: артефакт уже містить `node_modules`, на сервері нічого не збирається.
- `HOST` — адреса застосунку, вона потрібна в кроці 5.

## Крок 4. Користувач БД для Managed Identity застосунку

Ім'я користувача збігається з ім'ям Web App.

```bash
sqlcmd -S $SQL.database.windows.net -d $DB --authentication-method ActiveDirectoryDefault -b -Q "
CREATE USER [$APP] FROM EXTERNAL PROVIDER;
ALTER ROLE db_datareader ADD MEMBER [$APP];
ALTER ROLE db_datawriter ADD MEMBER [$APP];
GRANT EXECUTE TO [$APP];"
```

Застосунок отримує права як `aura_app` у варіанті А: читання, запис і EXECUTE, без DDL, тож security policy RLS змінити не може. Міграції виконує Entra-адміністратор сервера, тобто розробник, який запускає `deploy-paas.sh`. У замовника їх виконує ідентичність конвеєра (01, розділ 17.2).

Те саме можна зробити на порталі: SQL database → Query editor → вхід через Entra.

## Крок 5. Реєстрації в Entra і тестові користувачі

Виконайте [00-спільні-кроки](00-спільні-кроки.md), кроки 4–5, з `<HOST>` = значення `$HOST`.

## Крок 6. Налаштування застосунку

Значення з кроку 4.3 спільної частини:

```bash
TENANT_ID=<TENANT_ID>
API_CLIENT_ID=<API_CLIENT_ID>
SPA_CLIENT_ID=<SPA_CLIENT_ID>

az webapp config appsettings set -g $RG -n $APP --settings \
  ENTRA_TENANT_ID=$TENANT_ID \
  ENTRA_API_CLIENT_ID=$API_CLIENT_ID \
  ENTRA_API_AUDIENCE=$API_CLIENT_ID \
  SPA_ENVIRONMENT=sandbox-b \
  SPA_TENANT_ID=$TENANT_ID \
  SPA_CLIENT_ID=$SPA_CLIENT_ID \
  SPA_API_SCOPE=api://$API_CLIENT_ID/access_as_user \
  SPA_API_BASE_URL=/api
```

- `ENTRA_*` — налаштування API для перевірки токена (01, розділ 5.3).
- `SPA_*` — з них API збирає `/config.json` для SPA.

Зміна налаштувань перезапускає застосунок автоматично. Секретів у налаштуваннях немає, тож Key Vault у пісочниці не потрібен.

**Пошта.** Вихідний порт 25 в Azure заблоковано, а SMTP у пісочниці Б немає. Щоб перевірити листи, використайте варіант А з Mailpit або додайте налаштування `SMTP_HOST`, `SMTP_PORT=587`, `SMTP_USER` і `SMTP_PASSWORD` зовнішнього тестового SMTP-сервісу.

## Крок 7. Журнали

```bash
az webapp log config -g $RG -n $APP --docker-container-logging filesystem
az webapp log tail -g $RG -n $APP           # потік журналу; Ctrl+C — вихід
```

Необов'язково: портал → App Service → *Application Insights* → *Turn on Application Insights*. Так ви отримаєте трасування і метрики, як у замовника (01, розділ 17.6). На малих обсягах це безкоштовно (5 ГБ журналів на місяць).

## Крок 8. Розгорнути реліз

```bash
bash deploy/azure-sandbox/deploy-paas.sh dist/aura-0.1.0.tar.gz $RG $APP $SQL
```

Артефакт має відповідати контракту з [README](README.md#контракт-артефакту-збірки).

Що робить `deploy-paas.sh`:

1. Розпаковує артефакт локально.
2. Виконує нові міграції через go-sqlcmd від імені вашого `az login`.
3. Пакує `api/` і `spa/` у zip і розгортає його через `az webapp deploy`.
4. До 3 хвилин чекає відповіді `https://<HOST>/health`.

**Відкат.** Запустіть скрипт з попереднім артефактом. Міграції лише додають, тож попередня версія з базою сумісна (03, розділ 5.4). Тариф B1 не має deployment slots. Розгортання без простою через slot у замовника (01, розділ 17.5) можна відпрацювати, тимчасово перейшовши на S1: `az appservice plan update -g $RG -n $PLAN --sku S1`.

## Крок 9. Перевірити

```bash
curl -s https://$HOST/health
curl -s https://$HOST/config.json
```

Далі перевірте в браузері:

1. Вхід на `https://<HOST>` під `admin@...`.
2. Вхід під тестовим користувачем без призначення: має бути відмова `AADSTS50105`.
3. Вхід під менеджером фірми А: він бачить лише дані фірми А.

## Крок 10. Робота під час розробки і доступ інших розробників

**API локально, база в Azure SQL.** Тунель не потрібен: з'єднання йде напряму з вашої IP, дозволеної в брандмауері.

- Локальний `.env` API: `DB_HOST=$SQL.database.windows.net`, `DB_NAME=aura`, `DB_AUTH=default`. Тоді драйвер бере ваш вхід з `az login`. Ті самі `ENTRA_*`.
- SPA на `http://localhost:5173`; redirect URI додано в спільних кроках, 4.2.
- SSMS або Azure Data Studio: сервер `<SQL>.database.windows.net`, автентифікація *Microsoft Entra MFA*.

**Інший розробник.** Спершу [00-спільні-кроки](00-спільні-кроки.md), крок 6. Потім додайте його IP у брандмауер і створіть для нього користувача БД з тими самими правами, що в застосунку. Так локальний API під його обліковим записом поводиться як у продукті, і RLS перевіряється чесно.

```bash
az sql server firewall-rule create -g $RG -s $SQL -n dev-ivan \
  --start-ip-address <IP-Івана> --end-ip-address <IP-Івана>

sqlcmd -S $SQL.database.windows.net -d $DB --authentication-method ActiveDirectoryDefault -b -Q "
CREATE USER [ivan@$DOMAIN] FROM EXTERNAL PROVIDER;
ALTER ROLE db_datareader ADD MEMBER [ivan@$DOMAIN];
ALTER ROLE db_datawriter ADD MEMBER [ivan@$DOMAIN];
GRANT EXECUTE TO [ivan@$DOMAIN];"
```

Хто має запускати міграції, тобто розгортати, той має бути Entra-адміністратором сервера. Простіше створити групу `aura-sbx-sql-admins` і призначити адміністратором її: SQL server → Microsoft Entra ID → *Set admin*.

**RLS вручну** — той самий SQL, що в [інструкції А, крок 10](01-варіант-а-віртуальна-машина.md#крок-11-робота-з-пісочницею-під-час-розробки), виконаний під користувачем без прав db_owner.

## Крок 11. Вартість, щоденна робота і видалення

| Що | На місяць |
|---|---|
| App Service B1 (Linux) | ~$13, оплачується цілодобово, навіть якщо застосунок зупинено |
| Azure SQL, безкоштовна пропозиція | $0 у межах ліміту; потім пауза до наступного місяця |
| Application Insights | $0 до 5 ГБ журналів |
| **Разом з M365 Business Basic** | **~$20** |

Вимикати на ніч нічого не потрібно: база засинає сама, а план B1 оплачується однаково. Щоб платити менше, коли пісочниця тижнями не потрібна, видаліть план і застосунок і створіть їх заново кроком 3.

Видалити все:

```bash
az group delete -n $RG --yes        # App Service, план, сервер і база Azure SQL
```

Реєстрації в Entra і користувачі лишаються: вони спільні з варіантом А.

---

## Чим пісочниця відрізняється від середовищ замовника

| Компонент (01, розділ 17) | У замовника, варіант Б | У пісочниці |
|---|---|---|
| WAF | Azure WAF перед App Service; App Service приймає трафік лише від WAF | Немає: App Service відкритий в інтернет, HTTPS only |
| App Service | Тариф з deployment slots, за потреби другий екземпляр | B1, один екземпляр, без slots |
| Azure SQL | Тариф за навантаженням (02), Private Endpoint, Private DNS | Безкоштовна пропозиція, публічний endpoint з брандмауером |
| Мережа | vNET, VNet integration для вихідного трафіку | Немає |
| Key Vault, Storage для дайджестів ledger | Так | Немає: секретів немає, дайджести не потрібні |
| Вхід у БД | Managed Identity застосунку; Entra-адміністратор від замовника | Так само; адміністратор — розробник |
| Міграції | Ідентичність конвеєра (federated credentials) | Розробник через `az login` |
| Вхід користувачів | Entra замовника, групи `Aura-*-Users`, Conditional Access | Entra пісочниці, призначення окремим користувачам |
| SMTP | Релей замовника, порт 587 зі STARTTLS | Немає або зовнішній тестовий |
| Моніторинг | Application Insights, Log Analytics → SIEM | Журнал App Service; Application Insights за бажанням |
| Резервні копії | PITR 7–35 днів, LTR і геореплікація за політикою | Вбудовані копії з локальним резервуванням |

## Перехід у тенант замовника

- **Ресурси** описуються як код (Bicep або Terraform) з окремими параметрами для dev, test і prod (03, розділ 8.2). Команди кроків 2–4 і 6 — основа для цього шаблону.
- **`deploy-paas.sh`** — логіка без змін, але міграції виконує ідентичність конвеєра, а розгортання йде в slot з подальшим перемиканням.
- **Реєстрації** — `aura-api-dev` / `aura-spa-dev` і т. д., з призначенням групам `Aura-*-Users`.

## Типові проблеми

| Симптом | Причина і що робити |
|---|---|
| `az webapp create`: ім'я зайняте | Ім'я Web App глобальне; змініть `SFX` або `APP` |
| `NODE:24-lts` немає у списку | Візьміть найновіший рядок `NODE:…-lts` зі списку кроку 3 і повідомте команду: стек закладає Node.js 24 |
| `sqlcmd: unknown flag --authentication-method` | Запускається старий ODBC sqlcmd. Встановіть go-sqlcmd і переконайтеся, що в PATH він перший: `sqlcmd --version` |
| `Cannot open server ... client with IP address ... is not allowed` | Змінилася ваша IP; додайте нове правило брандмауера (крок 2) |
| `Login failed for user '<token-identified principal>'` у застосунку | Не виконано крок 4 або ім'я користувача БД не збігається з ім'ям Web App |
| Перший запит після простою — таймаут | База прокидається після автопаузи (~1 хв). Повторіть запит; у драйвері збільште таймаут з'єднання до 60 с |
| `SPA_DIR` в налаштуваннях має вигляд `C:/Program Files/Git/home/...` | Команду виконано без `MSYS_NO_PATHCONV=1` (крок 1); повторіть `appsettings set` |
| `AADSTS50011`, `AADSTS50105`, помилки `iss` / `aud` | Як у [інструкції А](01-варіант-а-віртуальна-машина.md#типові-проблеми): redirect URI, призначення користувача, `requestedAccessTokenVersion: 2` |
| `deploy-paas.sh`: health check не пройшов | `az webapp log tail -g $RG -n $APP`. Найчастіше API слухає не `PORT` з оточення або бракує налаштування |
