# Скрипти пісочниці Аури 6 в Azure

Покрокові інструкції — у [drafts/publicis/пісочниця](../../drafts/publicis/пісочниця/README.md).

| Скрипт | Варіант | Де виконується | Що робить |
|---|---|---|---|
| [setup-vm.sh](setup-vm.sh) | А: ВМ | На ВМ: `sudo bash setup-vm.sh <fqdn> <email>` | nginx, Node.js 24, SQL Server 2022 Developer, Mailpit, HTTPS, база і логіни, служба `aura-api` |
| [deploy.sh](deploy.sh) | А: ВМ | Git Bash або CI: `deploy.sh <artifact> <user@fqdn>` | Міграції під `aura_migrator`, перемикання релізу, health check, відкат |
| [deploy-paas.sh](deploy-paas.sh) | Б: App Service + Azure SQL | Git Bash після `az login`: `deploy-paas.sh <artifact> <rg> <app> <sql>` | Міграції через go-sqlcmd, zip-розгортання, health check |

Контракт артефакту збірки описано в [README інструкцій](../../drafts/publicis/пісочниця/README.md#контракт-артефакту-збірки).
