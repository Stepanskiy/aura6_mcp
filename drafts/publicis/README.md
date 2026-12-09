# Publicis

Рекламний холдинг на інфраструктурі Microsoft: Microsoft 365, Teams, Copilot, MS SQL, Azure. Варіант — [управлінський облік](../варіант-управлінський-облік/README.md). Загальна архітектура — у [корені](../README.md).

| № | Документ | Про що |
|---|---|---|
| 16 | [16-стек-microsoft-для-publicis.md](16-стек-microsoft-для-publicis.md) | Чи підходить стек «Entra ID + MS SQL + Node.js + IIS + React + Copilot». Частина 1 — для керівництва, частина 2 — для ІТ-служби: Entra, RLS у MS SQL, чому не Dataverse, IIS чи App Service, моделі Azure OpenAI в EU Data Zone, рівні ізоляції, чек-лист безпеки, відкриті питання |
| — | [нарада-з-глобалом/](нарада-з-глобалом/README.md) | Нарада з глобальною командою Publicis про ресурси Azure. Два варіанти розміщення: А — за схемою глобалу [Aura Architecture v2](<Publicis Ukraine Aura Architecture v2 2.pdf>) (ВМ Linux, три vNET, WAF, VPN і jumpbox, SQL Server 2022 на Linux); Б — керовані сервіси (App Service, Azure SQL), наша альтернатива. Внутрішнє: 17 — ресурси, авторизація, навантаження, середовища; 18 — питання глобалу і відповіді. Для клієнта: пакет документів 00–09 (архітектура, ресурси на 50–100 користувачів, доступ і RACI, план пілота, безпека, політики, персональні дані, профіль компанії, ліцензія) у Markdown і Word |
| — | [пісочниця/](пісочниця/README.md) | Покрокові інструкції: як розгорнути у власному тенанті пісочницю для розробки продукту, поки немає доступу до тенанта Publicis. Спільні кроки (тенант, Entra, тестові користувачі) і два варіанти: А — одна ВМ (nginx, Node.js 24, SQL Server 2022 Developer); Б — App Service + Azure SQL з Managed Identity. Скрипти — у [deploy/azure-sandbox](../../deploy/azure-sandbox/README.md) |
