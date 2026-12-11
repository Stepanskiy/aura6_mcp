# Aura 6: why we are building it and what it will do

Aura 6 · Version 0.2, December 2026 · Confidential

**About this document.** This is a short overview for the Publicis Groupe global team. It explains why we are building Aura 6, what it will do and what technology it will use. Aura 6 is in development now, so this document describes our plan. You can find more details in the full document package 00–09 (in Ukrainian). Developer: [TO FILL: company name].

**Aura in short.** Aura 6 will be a financial system for media agencies. It will not manage tasks or deadlines: it will track the money of each project. Each line of a media plan will have two sides: income from the client and cost from the supplier. Aura 6 will keep invoices and payments for these lines, and staff timesheets with the cost of the team's work. Users will load budgets from Excel and edit them in a simple web interface. Reports will show what was planned, invoiced and paid, and the margin of each project.

## 1. Why Aura 6

Aura is a system for management accounting in media agencies. Agencies have used it for about 20 years. Aura 6 will be the new version. It will replace the old version, Aura 3. We have seven reasons for this.

1. **The old platform has no future.** Aura 3 runs on an old, closed platform. In Ukraine, it is no longer possible to buy licences, get updates or find specialists for it in a stable way. It also does not meet the rules of an international group. Aura 6 will use different, open technology. It will have no parts of the old platform.
2. **AI is changing how software is built.** Because of AI, the way companies build software is changing fast. So Aura 6 will have a controlled core and allow any interface on top of it. The core will keep the data and check every business rule, every user right and every change. Web screens, Excel, Power BI, other systems or an AI assistant will all work through this core. New screens and reports will be quick to make, often with AI tools, but they will not be able to break the data or the rules, because the core checks every action. AI features themselves are a separate decision, outside the pilot.
3. **It will run in your environment.** Aura 6 will run in your own Microsoft Azure account, in an EU region that you choose. Users will sign in with their Publicis Microsoft account, and your security rules will apply. We will not keep your servers, your data or your keys. This fits the Group's choice of Microsoft and Azure.
4. **You will be able to trust the numbers.** The server will check all business rules, so users will not be able to get around them. The database itself will control which company data each user can see. The system will save every change: who made it and when. User actions will be saved in a log that shows any later change to it.
5. **It will be a modern web application.** Users will open Aura 6 in a browser. They will not need to install anything, and there will be no licence fees for each user. Screens can be different for each type of media. Users will be able to load budgets from Excel files as they get them.
6. **It will connect to other systems.** Aura 6 will have an open, documented interface (API). Other systems, for example project management or accounting, will be able to connect to it. Aura 6 will work together with Group systems. It will not replace them.
7. **We keep 20 years of knowledge.** Aura 6 is a new design of Aura 3, not a system that starts from zero. Users will see the ideas they already know. We will move the old data into Aura 6. During the pilot, we will check that Aura 6 shows the same numbers as Aura 3.

## 2. What Aura 6 will do

Aura 6 will be a financial system, not a project management tool. It will not manage tasks, deadlines or people. It will track the money of each project: income, costs, invoices, payments, the cost of staff time, and margin.

| Area | What the system will do |
|---|---|
| Projects | Keep projects by company, client, brand, business line, year and manager |
| Media plans | Each line of a media plan (a "job") will have two sides: income from the client and cost from the supplier. Each side will have its own currency and amount |
| Invoices | Keep invoices to clients and from suppliers, with a line for each job. Each invoice in Aura will match one invoice in the accounting system, so the numbers in both systems agree |
| Payments | Keep payments for invoices. At first, users will enter them by hand. The system will then split each payment between jobs by a fixed rule: the oldest job is paid first (FIFO). Users will not be able to change this split by hand |
| Timesheets | Employees will record the hours they spend on each project. The system will calculate the cost of this time by rates that the agency sets, and add it to the cost of the project. So the margin will show not only media costs, but also the cost of the team's work |
| Plan versions and history | Save versions of the media plan, so users can compare the plan with the real result. Show who changed what and when |
| Reports | Show what was planned, what was invoiced and what was paid, the cost of staff time, and the margin. Export reports to Excel |
| Import | Load budgets from Excel files. The files will not be saved after loading |
| Access | Each user will have a role: view, edit or admin. Each user will see only the companies that they have access to |

**What Aura 6 will not do:** bookkeeping, tax and legal reports, payroll, planning of project tasks and deadlines, saving documents or media files, and Group consolidation. Accounting will stay in the accounting system, and payroll will stay in the HR system.

**Size:** 50–100 users for each holding. Each holding will have its own copy of the system and its own database.

## 3. Technology

| Part | Technology | Why we will use it |
|---|---|---|
| Screens | React, TypeScript, Vite; Fluent UI | The most popular tools for web applications. Fluent UI is made by Microsoft, so the screens will look like Microsoft 365. Light, dark and high-contrast modes will be available |
| Sign-in | Microsoft Entra ID, MSAL | Users will sign in with their work account. Two-step check and Publicis sign-in rules will work automatically. Aura will never see passwords |
| Server | Node.js 24, Fastify, TypeScript | The server and the screens will use the same language. Microsoft supports Node.js in Azure in the same way as .NET |
| Interface rules | Zod, OpenAPI | The server will check every request against a fixed format. The interface will be described in a standard way, so other systems can connect easily |
| Database access | Kysely | Safe, typed database queries. Changes to the database will be simple SQL scripts that your database team can read |
| Database | SQL Server 2022 or Azure SQL Database | Will control access to each company's data, keep the history of changes and keep a protected log of actions. Amounts of money will be stored exactly, without rounding errors |
| Hosting | Microsoft Azure, your account, EU region | Two options with the same code: virtual machines, as in the plan from your IT team, or ready-made Azure services (App Service and Azure SQL) |
| Entry from the internet | Azure Web Application Firewall | The only way into the system from the internet. It will block dangerous requests |

**Which hosting option to choose.**

- **Ready-made Azure services (PaaS)** fit when the application is standard (a web application, an API, a normal SQL database) and you do not want to manage servers. For a typical web application with a database and sign-in through Entra ID, the most convenient choice is usually App Service with Azure SQL. App Service has built-in sign-in through Entra ID ("Easy Auth").
- **Virtual machines (IaaS)** are needed when you want full control, or when some special software cannot run on PaaS. Examples: a server with its own licence rules, special Windows services, non-standard settings of the operating system, or moving an existing server "as is" (lift-and-shift).

**Resources for the first year (50–100 users).**

| Load and data | 50 users | 100 users |
|---|---|---|
| Users at the same time at peak (40 %) | 20 | 40 |
| Requests per second at peak | 2.4 | 4.8 |
| Requests per second with a reserve ×5 | 12 | 24 |
| Database size after the first year | ~0.6 GB | ~1 GB |
| Database size after five years | ~3 GB | ~5 GB |

The production resources will be the same for 50 and for 100 users.

| Option A: virtual machines | CPU | Memory | Disk (Premium SSD) |
|---|---|---|---|
| Front end (nginx: screens, requests to the Backend) | 2 vCPU | 4 GB | System disk |
| Backend (API and SQL Server 2022) | 4 vCPU | 16 GB; 32 GB with reserve | System disk; SQL data 128 GB; SQL log 64 GB; backups 128 GB |
| JumpBox / Log Collector | 2 vCPU | 4 GB | System disk; logs 128 GB |
| **Total** | **8 vCPU** | **24 GB; 40 GB with reserve** | **~450 GB and system disks** |

| Option B: Azure services (PaaS) | CPU | Memory | Disk |
|---|---|---|---|
| App Service (screens and API) | 1 vCPU per instance; 1 instance, 2 with reserve | 4 GB per instance | Included in the service |
| Azure SQL Database | S1 (20 DTU); S2 (50 DTU) with reserve | Managed by Azure | Up to 250 GB included; ~1 GB used in the first year |

- **CPU.** One vCPU with Node.js will handle hundreds of light requests per second. Even with a reserve ×5 (24 requests per second), the API will use a small part of one vCPU. The heaviest work will be reports (planned, invoiced and paid; margin). They will run in the database, and indexes will keep them fast. The Backend in option A has 4 vCPU because this is the minimum for SQL Server licensing on a virtual machine, not because of the number of requests.
- **Memory.** On the Backend, SQL Server will get about 10–11 GB and the API about 2 GB. Memory, not CPU, will define the size of the Backend. The setup with reserve (32 GB) will give room for heavy reports when the agency closes a period.
- **Disk.** The data will grow by about 1 GB per year. The disks are sized for backups (a full copy every day, the transaction log every 15 minutes) and for logs, not for the data. Even if the real data is 10 times larger, the disks will be enough.
- **Development and test.** In option A, test will have the same sizes as production, so that the load test gives real numbers. Development: Front end 1–2 vCPU and 1–4 GB, Backend 2 vCPU and 8 GB. In option B: development on App Service B1 (1 vCPU, 1.75 GB) and Azure SQL Serverless (0.5–1 vCore); test on App Service B2 (2 vCPU, 3.5 GB) and Azure SQL S0–S1.
- These sizes are our proposal. We will check them with a load test before launch and review them after the first month of work.

**How the system will be built.**

- The server will do all the work. The browser will only show data and send user actions.
- The server will check every change: the format, the user's rights and the business rules. If a user sends the same action twice, the system will save it only once.
- Data will be protected twice: first by the server, then by the database. If one check fails, the other one will still work.
- There will be no passwords or secret keys in the code.
- Each new version will come with a full list of all its parts (SBOM). Aura 6 will have no parts from Russia or Belarus.

**Why not .NET?** .NET is also a good choice in Azure. We chose Node.js because the server and the screens can use one language. If the Group requires .NET, the design will stay the same. Only the server code will change.

**Why not Power Platform or Dataverse?** Aura 6 needs a normal database for safe transactions, for access control by company, and for splitting payments on the server. If the Group later wants to use Power Apps or Power BI with Aura data, they will be able to connect through the Aura interface or through standard database views. There will be no need to move the data to Dataverse.
