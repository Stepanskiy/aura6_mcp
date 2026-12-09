# Aura 6: why we are building it and what it does

Aura 6 · Version 0.1, December 2026 · Confidential

**About this document.** This is a short overview for the Publicis Groupe global team. It explains why we are building Aura 6, what it does and what technology it uses. You can find more details in the full document package 00–09 (in Ukrainian). Developer: [TO FILL: company name].

## 1. Why Aura 6

Aura is a system for management accounting in media agencies. Agencies have used it for about 20 years. Aura 6 is the new version. It will replace the old version, Aura 3. We have six reasons for this.

1. **The old platform has no future.** Aura 3 runs on an old, closed platform. In Ukraine, it is no longer possible to buy licences, get updates or find specialists for it in a stable way. It also does not meet the rules of an international group. Aura 6 uses different, open technology. It has no parts of the old platform.
2. **It runs in your environment.** Aura 6 runs in your own Microsoft Azure account, in an EU region that you choose. Users sign in with their Publicis Microsoft account, and your security rules apply. We do not keep your servers, your data or your keys. This fits the Group's choice of Microsoft and Azure.
3. **You can trust the numbers.** The server checks all business rules, so users cannot get around them. The database itself controls which company data each user can see. The system saves every change: who made it and when. User actions are saved in a log that shows any later change to it.
4. **It is a modern web application.** Users open Aura 6 in a browser. They do not need to install anything, and there are no licence fees for each user. Screens can be different for each type of media. Users can load budgets from Excel files as they get them.
5. **It connects to other systems.** Aura 6 has an open, documented interface (API). Other systems, for example project management or accounting, can connect to it. Aura 6 works together with Group systems. It does not replace them.
6. **We keep 20 years of knowledge.** Aura 6 is a new design of Aura 3, not a system that starts from zero. Users will see the ideas they already know. We move the old data into Aura 6. During the pilot, we check that Aura 6 shows the same numbers as Aura 3.

## 2. What Aura 6 does

| Area | What the system does |
|---|---|
| Projects | Keeps projects by company, client, brand, business line, year and manager |
| Media plans | Each line of a media plan (a "job") has two sides: income from the client and cost from the supplier. Each side has its own currency and amount |
| Invoices | Keeps invoices to clients and from suppliers, with a line for each job. Each invoice in Aura matches one invoice in the accounting system, so the numbers in both systems agree |
| Payments | Keeps payments for invoices. At first, users enter them by hand. The system then splits each payment between jobs by a fixed rule: the oldest job is paid first (FIFO). Users cannot change this split by hand |
| Plan versions and history | Saves versions of the media plan, so users can compare the plan with the real result. Shows who changed what and when |
| Reports | Shows what was planned, what was invoiced and what was paid, and the margin. Exports reports to Excel |
| Import | Loads budgets from Excel files. The files are not saved after loading |
| Access | Each user has a role: view, edit or admin. Each user sees only the companies that they have access to |

**What Aura 6 does not do:** bookkeeping, tax and legal reports, saving documents or media files, and Group consolidation. Accounting stays in the accounting system.

**Size:** 50–100 users for each holding. Each holding has its own copy of the system and its own database.

## 3. Technology

| Part | Technology | Why we use it |
|---|---|---|
| Screens | React, TypeScript, Vite; Fluent UI | The most popular tools for web applications. Fluent UI is made by Microsoft, so the screens look like Microsoft 365. Light, dark and high-contrast modes are available |
| Sign-in | Microsoft Entra ID, MSAL | Users sign in with their work account. Two-step check and Publicis sign-in rules work automatically. Aura never sees passwords |
| Server | Node.js 24, Fastify, TypeScript | The server and the screens use the same language. Microsoft supports Node.js in Azure in the same way as .NET |
| Interface rules | Zod, OpenAPI | The server checks every request against a fixed format. The interface is described in a standard way, so other systems can connect easily |
| Database access | Kysely | Safe, typed database queries. Changes to the database are simple SQL scripts that your database team can read |
| Database | SQL Server 2022 or Azure SQL Database | Controls access to each company's data, keeps the history of changes and keeps a protected log of actions. Amounts of money are stored exactly, without rounding errors |
| Hosting | Microsoft Azure, your account, EU region | Two options with the same code: virtual machines, as in the plan from your IT team, or ready-made Azure services (App Service and Azure SQL) |
| Entry from the internet | Azure Web Application Firewall | The only way into the system from the internet. It blocks dangerous requests |

**How the system is built.**

- The server does all the work. The browser only shows data and sends user actions.
- The server checks every change: the format, the user's rights and the business rules. If a user sends the same action twice, the system saves it only once.
- Data is protected twice: first by the server, then by the database. If one check fails, the other one still works.
- There are no passwords or secret keys in the code.
- Each new version comes with a full list of all its parts (SBOM). Aura 6 has no parts from Russia or Belarus.

**Why not .NET?** .NET is also a good choice in Azure. We chose Node.js because the server and the screens can use one language. If the Group requires .NET, the design stays the same. Only the server code changes.

**Why not Power Platform or Dataverse?** Aura needs a normal database for safe transactions, for access control by company, and for splitting payments on the server. If the Group later wants to use Power Apps or Power BI with Aura data, they can connect through the Aura interface or through standard database views. There is no need to move the data to Dataverse.
