# 🍣 RestoAdmin

> Restaurant order-management platform: an admin dashboard plus a WhatsApp ordering bot driven by a local LLM. This repository orchestrates the whole stack with Docker Compose. *Case study: ReiSushi.*

![Angular](https://img.shields.io/badge/Angular-21.1.4-DD0031?style=flat-square&logo=angular&logoColor=white)
![.NET](https://img.shields.io/badge/.NET-10-512BD4?style=flat-square&logo=dotnet&logoColor=white)
![PostgreSQL](https://img.shields.io/badge/PostgreSQL-18-336791?style=flat-square&logo=postgresql&logoColor=white)
![Redis](https://img.shields.io/badge/Redis-7-DC382D?style=flat-square&logo=redis&logoColor=white)
![n8n](https://img.shields.io/badge/n8n-Automation-EA4B71?style=flat-square&logo=n8n&logoColor=white)
![Docker](https://img.shields.io/badge/Docker-Compose-2496ED?style=flat-square&logo=docker&logoColor=white)
![License](https://img.shields.io/badge/License-MIT-green?style=flat-square)

---

## 📑 Table of Contents

- [Overview](#-overview)
- [Repositories](#-repositories)
- [Key Features](#-key-features)
- [System Architecture](#-system-architecture)
- [Services & Ports](#-services--ports)
- [Screenshots](#-screenshots)
- [Prerequisites](#-prerequisites)
- [Quick Start](#-quick-start)
- [First-Time Setup of the Bot](#-first-time-setup-of-the-bot)
- [Default Credentials](#-default-credentials)
- [Configuration](#-configuration)
- [Database](#-database)
- [Backend API at a Glance](#-backend-api-at-a-glance)
- [Useful Docker Commands](#-useful-docker-commands)
- [Troubleshooting](#-troubleshooting)
- [License](#-license)
- [Author](#-author)

---

## 🔍 Overview

RestoAdmin has two faces:

1. **Admin dashboard** — an Angular SPA where administrators and operators manage the order lifecycle (pending, ready, cancelled), the product catalog and staff accounts, with role-based access.
2. **WhatsApp ordering bot** — customers place orders by chatting on WhatsApp (text, voice notes or shared locations). **Evolution API** receives the messages and forwards them to **n8n**, where an AI agent (a ~4B-parameter model served locally by **LM Studio**) understands the request. Confirmed orders are registered through the backend API and appear in the dashboard.

Everything runs in Docker except the LLM, which runs on the host machine through LM Studio.

---

## 🧭 Repositories

The project is split into four repositories. **This one** contains the orchestration and the integrated documentation; each component keeps its own code.

| Repository | Content |
|------------|---------|
| [**RestoAdmin-Platform**](https://github.com/ReyesXTech/RestoAdmin-Platform) *(this repo)* | `docker-compose.yml`, database init scripts, configuration template, overall documentation |
| [RestoAdminFrontend](https://github.com/ReyesXTech/RestoAdminFrontend) | Angular dashboard (served by nginx) |
| [RestoAdminBackend](https://github.com/ReyesXTech/RestoAdminBackend) | ASP.NET Core API (Clean Architecture, CQRS) |
| [RestoAdmin_n8n-order-bot](https://github.com/ReyesXTech/RestoAdmin_n8n-order-bot) | n8n workflows of the ordering bot |

The compose file builds the frontend and the backend **directly from their GitHub repositories**, so you do not need Node.js or the .NET SDK installed.

---

## ✨ Key Features

| Module | Description |
|--------|-------------|
| **📦 Order Management (Kanban)** | Board with `Pending` and `Ready` columns, sorted by desired delivery time. |
| **❌ Cancelled Orders** | Dedicated view with client details, timestamps and order restoration. |
| **🕐 Order History** | Searchable log grouped by date; filter by status, date range, client name or phone. |
| **🍽️ Product Catalog** | CRUD for menu items: photo upload, ingredients, category, price (CUP), active/inactive toggle. |
| **👥 User & Role Management** | Staff accounts with roles `Admin` and `Operador`; only admins manage users. |
| **⚙️ System Settings** | Dark/Light theme, preview modes and branding. |
| **💱 Exchange Rates** | USD/EUR reference values shown in the dashboard and quoted by the bot. |
| **🤖 WhatsApp Ordering Bot** | Conversational ordering through an LLM agent in n8n: product search with photos, customer recognition, order confirmation and cancellation. Understands text, voice notes (speech-to-text) and shared locations. |

---

## 🏗 System Architecture

All containers share one Docker network and reach each other by **service name**. LM Studio is the only component outside Docker; n8n reaches it through `host.docker.internal`. Voice notes and locations use two optional external APIs.

```mermaid
flowchart LR
    ADM([Admin / Operator<br/>Browser]) -->|:4200| FE

    CUS([Customer<br/>WhatsApp]) <--> WA((WhatsApp))
    WA <--> EVO

    subgraph DOCKER["Docker · restoadmin-network"]
        FE[Frontend<br/>Angular + nginx]
        BE[Backend API<br/>.NET]
        DB[(PostgreSQL)]
        RD[(Redis)]
        EVO[Evolution API]
        N8N[n8n<br/>Workflows + Agent]

        FE -->|/api · /images| BE
        BE -->|EF Core| DB
        EVO -->|webhook| N8N
        N8N -->|replies| EVO
        N8N -->|reads, drafts<br/>SQL| DB
        N8N -->|buffer, locks| RD
        N8N -->|confirmed orders<br/>X-Api-Key| BE
        EVO --> DB
        EVO --> RD
    end

    N8N -->|host.docker.internal| LLM[LM Studio<br/>LLM ~4B<br/>on the host]
    N8N -.->|voice notes| GROQ[Groq API<br/>speech-to-text]
    N8N -.->|locations| LIQ[LocationIQ<br/>reverse geocoding]
```

### How an order flows

1. The customer writes to the WhatsApp number linked to **Evolution API**.
2. Evolution forwards the event to **n8n** through a webhook. Voice notes are transcribed and shared locations are converted into an address.
3. Messages that arrive close together are **buffered in Redis** and joined into one; a Redis lock prevents two agent runs for the same customer at once.
4. The n8n agent sends the conversation to the **LLM (LM Studio)** and uses tools to answer.
5. **Read-only queries** (menu, prices, customer data, past orders, exchange rate) go straight to the database.
6. While the customer is ordering, the agent keeps an **order draft** in the `draft_order` table (function `upsert_draft`). The backend never sees drafts.
7. When the customer confirms, the **Confirm Order** workflow validates the draft, creates or updates the customer through the API, and sends **one complete order** to `POST /api/orders`. The backend validates it and persists it.
8. n8n replies to the customer through Evolution API (text and product photos).
9. The **dashboard** reads everything through the backend API, so confirmed orders appear on the Kanban board. Incomplete orders never reach the screen.

> The dashboard never talks to the database directly. Its nginx server forwards `/api/` and `/images/` to the backend, so the browser only talks to one origin.

---

## 🔌 Services & Ports

| Service | Container | Image / source | Host → Container | Purpose |
|---------|-----------|----------------|:----------------:|---------|
| `frontend` | `restoadmin-frontend` | built from RestoAdminFrontend | **4200 → 80** | Angular app + nginx |
| `backend` | `restoadmin-backend` | built from RestoAdminBackend | **5000 → 8080** | REST API |
| `postgres` | `restoadmin-db` | `postgres:18-alpine` | **5433 → 5432** | Database |
| `redis` | `restoadmin-redis` | `redis:7-alpine` | *not exposed* | Evolution cache, n8n message buffer and locks |
| `evolution` | `restoadmin-evolution-evoapicloud` | `evoapicloud/evolution-api` (pinned) | **8081 → 8080** | WhatsApp gateway |
| `n8n` | `restoadmin-n8n` | `rxchi1d/n8n-ffmpeg` (pinned) | **5678 → 5678** | Workflows & LLM agent |

**From your machine**

| Service | URL |
|---------|-----|
| Dashboard | http://localhost:4200 |
| Backend API / Swagger | http://localhost:5000 · http://localhost:5000/swagger |
| n8n | http://localhost:5678 |
| Evolution API | http://localhost:8081 |
| PostgreSQL | `localhost:5433` |

**Between containers**

| From → To | Address |
|-----------|---------|
| Frontend (nginx) → Backend | `http://backend:8080` |
| Backend → PostgreSQL | `postgres:5432` |
| Evolution → PostgreSQL | `postgres:5432` (schema `evolution`) |
| Evolution → Redis | `redis://restoadmin-redis:6379` |
| n8n → PostgreSQL | `postgres:5432`, database `restoadmin` |
| n8n → Redis | `redis:6379` |
| n8n → Backend | `http://host.docker.internal:5000` or `http://backend:8080` |
| n8n → Evolution API | `http://restoadmin-evolution-evoapicloud:8080` or `http://host.docker.internal:8081` |
| Evolution → n8n (webhook) | `http://restoadmin-n8n:5678/webhook/<path>` |
| n8n → LM Studio | `http://host.docker.internal:<lmstudio-port>/v1` |

> **Why can the backend and Evolution both use 8080?** Each container has its own network identity, so two containers can listen on the same *internal* port. Only the **host** ports (left side of the mapping) must be unique.
>
> **Why 5433 for PostgreSQL?** To avoid clashing with a PostgreSQL already installed on the host (5432). Containers always use 5432 internally.
>
> ⚠️ The n8n workflows reference the container names and the host ports `5000` / `8081`. Do not rename them without updating the workflows.

---

## 📸 Screenshots

| Order Board (Kanban) | Cancelled Orders |
|:---:|:---:|
| ![Orders](docs/screenshots/pedidos.png) | ![Cancelled Orders](docs/screenshots/pedidos_cancelados.png) |

| Product Catalog | Order History |
|:---:|:---:|
| ![Products](docs/screenshots/productos.png) | ![History](docs/screenshots/historial.png) |

| User Management |
|:---:|
| ![Users](docs/screenshots/usuarios.png) |

---

## ✅ Prerequisites

- **Docker** with Docker Compose v2 (Docker Desktop on Windows/macOS).
- **Internet access** on the first run (base images are pulled and the backend/frontend are built).
- **Access to the private source repositories** — see [Building from private repositories](#building-from-private-repositories).
- **LM Studio** on the host, with a ~4B model loaded (tested with `qwen3.5-4b`) and the **local server enabled**. Any free port works.
- **A mobile phone line** to link to Evolution API (QR code scan). The bot currently works with Cuban phone numbers.
- *(Optional)* a **Groq** API key for voice-note transcription and a **LocationIQ** key for shared locations.
- Free host ports: `4200`, `5000`, `5433`, `5678`, `8081` (configurable in `.env`, but see the note about the workflows above).
- 8 GB of RAM recommended (the containers use ~700 MB at idle, plus the memory the LLM needs).

---

## 🚀 Quick Start

```bash
# 1. Clone this repository
git clone https://github.com/ReyesXTech/RestoAdmin-Platform.git
cd RestoAdmin-Platform

# 2. Create your configuration and edit it (passwords, keys...)
cp .env.example .env          # Windows (cmd/PowerShell): copy .env.example .env

# 3. Build and start everything
docker compose up -d --build

# 4. Check that all services are up (postgres, redis → "healthy")
docker compose ps
```

On the **first start** the system prepares itself:

- PostgreSQL runs the scripts in `db/init/` (bot tables and the `upsert_draft` function).
- The backend **applies its database migrations** and **creates the initial admin user** if there are no users.

Open **http://localhost:4200** and sign in with the [default credentials](#-default-credentials). The API documentation is at **http://localhost:5000/swagger**.

> The database starts **empty**: create your products (with photos) and set the exchange rate from the dashboard before testing the bot, because the bot reads both.

### Building from private repositories

The four repositories are **private**, so `docker compose` cannot clone them anonymously. Two options:

1. **Local clones (recommended)** — clone the code repositories next to this one:

   ```bash
   git clone https://github.com/ReyesXTech/RestoAdminBackend.git
   git clone https://github.com/ReyesXTech/RestoAdminFrontend.git
   ```

   and point the build contexts at them in `.env`:

   ```dotenv
   BACKEND_CONTEXT=../RestoAdminBackend
   FRONTEND_CONTEXT=../RestoAdminFrontend
   ```

2. **Personal access token in the URL** — only for CI:

   ```dotenv
   BACKEND_CONTEXT=https://<user>:<token>@github.com/ReyesXTech/RestoAdminBackend.git#main
   ```

   Never commit that URL: `.env` is ignored, but a token in a committed file is a leak.

### Stop / remove

```bash
docker compose down        # stop and remove containers (data is kept in volumes)
docker compose down -v     # ⚠️ also deletes all data (database, images, n8n)
```

---

## 🤖 First-Time Setup of the Bot

The dashboard works right after the Quick Start. To enable the WhatsApp bot:

1. **LM Studio** — load a model and start the local server (note the port).
2. **n8n** — open http://localhost:5678 and create your owner account.
3. **Community nodes** — in *Settings → Community nodes* install the packages the workflows use: `n8n-nodes-evolution-api`, `n8n-nodes-msg-buffer`, `n8n-nodes-groq`, `n8n-nodes-transcribe-audio` and `n8n-nodes-lmstudio`.
4. **Workflows** — import the workflows from the [n8n repository](https://github.com/ReyesXTech/RestoAdmin_n8n-order-bot) (main workflow + the *Confirm Order Tool* and *Writing* sub-workflows) following the instructions there. Import with the n8n CLI so the workflow IDs are preserved: the main workflow calls the sub-workflows by ID.
5. **Credentials** — create the ones the workflows use:

   | n8n credential | Values |
   |----------------|--------|
   | PostgreSQL | Host `postgres` · Port `5432` · Database `restoadmin` · User/password from `.env` |
   | Redis | Host `redis` · Port `6379` |
   | Evolution API | URL `http://restoadmin-evolution-evoapicloud:8080` · API key = `EVOLUTION_API_KEY` |
   | Header Auth | Header `apikey` = `EVOLUTION_API_KEY` (for direct HTTP calls to Evolution) |
   | OpenAI (LM Studio) | Base URL `http://host.docker.internal:<port>/v1` · any API key text |
   | Groq *(optional)* | Your Groq API key |

   The backend API key (`AGENT_API_KEY`) is sent in the `X-Api-Key` header by the HTTP nodes that call the backend.
6. **Model** — select your model in the *Local Model* node. Changing the model or the LM Studio port only requires editing that node and the OpenAI credential.
7. **Evolution API** — open http://localhost:8081/manager (or use the API), create an instance and **scan the QR code** with the phone line.
8. **Webhook** — configure the instance webhook to `http://restoadmin-n8n:5678/webhook/<path>` (the path of the *WhatsApp Webhook* node), subscribed to the `MESSAGES_UPSERT` and `PRESENCE_UPDATE` events.
9. **Publish** the main workflow **and** the *Confirm Order Tool* and *Writing* sub-workflows in n8n (the main workflow cannot call them otherwise). Only one main workflow can be published, since they share the webhook path.

---

## 🔐 Default Credentials

| Application | Username | Password |
|-------------|----------|----------|
| **Dashboard (Admin)** | `admin` | `Admin123!` *(configurable through `ADMIN_PASSWORD` in `.env` before the first start)* |

> ⚠️ For development only. Change every secret in `.env` before any real deployment. The admin password is applied **only when the database has no users**; afterwards change it from the dashboard.

---

## ⚙️ Configuration

Everything is configured in the `.env` file (see [`.env.example`](.env.example)).

| Variable | Description |
|----------|-------------|
| `POSTGRES_USER`, `POSTGRES_PASSWORD`, `POSTGRES_DB` | Database credentials and name (`restoadmin`) |
| `JWT_SECRET_KEY` | JWT signing key, **minimum 32 characters** |
| `AGENT_API_KEY` | Key the n8n workflows send in `X-Api-Key`; **must match the workflows** |
| `ADMIN_PASSWORD`, `ADMIN_PHONE` | Initial admin user (used only on an empty database) |
| `ASPNETCORE_ENVIRONMENT` | `Development` enables Swagger |
| `EVOLUTION_API_KEY` | Global API key of Evolution API; **must match the n8n credentials** |
| `WHATSAPP_WEB_VERSION` | WhatsApp Web version used by Evolution sessions |
| `GLOBAL_PROXY` | *(Optional)* proxy for WhatsApp sessions |
| `BACKEND_CONTEXT`, `FRONTEND_CONTEXT` | Where the images are built from. Defaults to the GitHub repos; use `...git#<branch>` for another branch or a relative path (e.g. `../RestoAdminBackend`) for a local clone |
| `EVOLUTION_IMAGE`, `N8N_IMAGE` | Tested images, pinned by digest for reproducible installs |
| `*_PORT` | Host ports of each service |

> 🔒 Never commit `.env`. Avoid the characters `; $ " ' @ : /` in passwords, since they are embedded in connection strings.

---

## 🗄 Database

A single PostgreSQL database (`restoadmin`) serves all components. Each part is created and owned by a different mechanism:

| What | Created by | When |
|------|------------|------|
| Backend tables (`Users`, `Customers`, `Products`, `Orders`, `OrderItems`, `CurrentExchangeRates`, `TokenBlacklist`, `IdempotencyKeys`) | **EF Core migrations**, applied by the backend at startup | Every start (only pending migrations run) |
| Bot objects (`draft_order`, `conversation_state`, `n8n_chat_histories`, function `upsert_draft`) | `db/init/01-n8n-schema.sql` | First start with an empty volume |
| Evolution API tables (schema `evolution`) | Evolution API itself | First start |

**Persistent volumes:** `postgres_data` (database), `redis_data`, `images_data` (product photos uploaded from the dashboard) and `restoadmin_n8n_data` (n8n workflows, credentials and community nodes).

> ⚠️ **Integration contract:** the n8n workflows query some backend tables directly (`Products`, `Customers`, `Orders`, `OrderItems`, `CurrentExchangeRates`) using their exact table and column names. If the backend schema changes (renamed tables or columns), update the workflows too.

> The scripts in `db/init/` run **only when the database volume is empty**. If you change them later, apply the change manually with `psql` or recreate the volume (`docker compose down -v`, which erases data).

Connect from your machine with any SQL client: host `localhost`, port `5433`, database `restoadmin`.

---

## 🔌 Backend API at a Glance

Full interactive documentation: **http://localhost:5000/swagger**. Details live in the [backend repository](https://github.com/ReyesXTech/RestoAdminBackend).

**Authentication**

| Client | Mechanism |
|--------|-----------|
| Dashboard | JWT: `POST /api/auth/login` → header `Authorization: Bearer <token>` |
| n8n workflows | API key: header `X-Api-Key: <AGENT_API_KEY>` |

**Access summary** *(derived from the controllers)*

| Resource | Access |
|----------|--------|
| `/api/auth/login` | Public |
| `/api/auth/logout` | JWT |
| `/api/orders` list, detail, `ready`, `revert-to-pending` | JWT |
| `/api/orders` create, update, `cancel`, `cancel-pending-from-today` | JWT or API key |
| `/api/customers` create, update by phone | JWT or API key |
| `/api/customers` queries | JWT |
| `/api/exchangerates/current` GET | JWT or API key |
| `/api/exchangerates/current` PUT, `/api/products`, `/api/images/upload` | JWT |
| `/api/users` | JWT + role `Admin` |

**Roles:** `Admin` and `Operador` can do everything in the dashboard except user management, which is `Admin` only.

**Order statuses:** `Pendiente` → `Listo`, or `Cancelado` (a cancelled or ready order can be reverted to `Pendiente`).

**Creating an order** — `POST /api/orders` (this is what the bot calls after the customer confirms):

```json
{
  "clientName": "Juan Pérez",
  "phone": "+5350000000",
  "deliveryAddress": {
    "city": "La Habana",
    "municipality": "Playa",
    "street": "Calle 1 #123",
    "additionalInfo": "Casa azul"
  },
  "desiredDeliveryTimeAtLocal": "2026-11-29T20:30:00",
  "items": [
    { "productId": "00000000-0000-0000-0000-000000000000", "quantity": 2 }
  ]
}
```

Rules enforced by the backend:

- The delivery time must be **in the future and on the current day** (local Cuba time).
- Every product must exist and be **active**; name and price are always taken from the database, never from the request.
- An empty `city` becomes `La Habana`.
- If the phone number does not belong to a customer yet, the customer is created automatically.

---

## 🧰 Useful Docker Commands

```bash
docker compose logs -f backend                 # follow logs of one service
docker compose restart n8n                     # restart one service
docker compose up -d --build backend           # rebuild one service (then: docker compose restart frontend)
docker exec -it restoadmin-db psql -U postgres -d restoadmin   # SQL shell
docker network inspect restoadmin_restoadmin-network           # inspect the network
docker stats                                   # resource usage
```

---

## 🩺 Troubleshooting

| Problem | Likely cause / fix |
|---------|--------------------|
| `docker compose up` stops with *Set X in .env* | A required variable is missing in `.env`. |
| Build fails fetching the GitHub repo | Check internet access, or clone the repos locally and set `BACKEND_CONTEXT` / `FRONTEND_CONTEXT` to relative paths. |
| Port already in use | Another process uses the host port. Change the matching `*_PORT` in `.env` (and update the workflows if it is 5000 or 8081). |
| Backend restarts in a loop | `docker compose logs backend`: usually a migration error or a wrong `POSTGRES_*` value. |
| Dashboard shows *502 Bad Gateway* after rebuilding the backend | nginx caches the backend address: `docker compose restart frontend`. |
| Product photos do not show in the dashboard | Check that the frontend image includes the `/images/` proxy in its `nginx.conf` and that the photos exist in the `images_data` volume. |
| Uploading a photo fails with *413* | The frontend `nginx.conf` needs `client_max_body_size` ≥ 5 MB. |
| Cannot log in as `admin` | The database already had users (the admin is created only on an empty database), or `ADMIN_PASSWORD` was changed after the first start. |
| Changed `db/init/*.sql` but nothing happens | Init scripts run only on an empty volume (see [Database](#-database)). |
| n8n shows *unknown node* when importing workflows | Install the community nodes listed in [First-Time Setup](#-first-time-setup-of-the-bot). |
| n8n cannot reach the LLM | Check that the LM Studio server is running and use `host.docker.internal:<port>`, not `localhost`. |
| n8n cannot reach the backend or Evolution | Use the addresses from [Services & Ports](#-services--ports), not `localhost`. |
| Backend returns 401 to n8n | `AGENT_API_KEY` in `.env` and the key in the n8n nodes differ. |
| Backend rejects the delivery time | It must be later today in Cuba local time; check the time zone of n8n and the backend container. |
| Evolution does not deliver messages to n8n | The instance webhook must use `http://restoadmin-n8n:5678/webhook/<path>` and the main workflow must be **active**. |
| Evolution shows `open` but new messages never arrive (only old history does) | The WhatsApp socket went stale, a known Baileys issue after long sessions or many restarts. Fix: `docker compose restart evolution`. The QR scan is not needed: the session is stored in the database. |
| WhatsApp says *Couldn't link device, try again later* | The account already has 4 linked devices, or too many attempts in a short window. Remove old *Evolution API* entries under *Linked devices* and wait 30–60 minutes before retrying. |
| The bot answers your own messages | The `From me?` filter in the main workflow must send `fromMe == false` to the processing branch. Own messages (`fromMe == true`) are ignored on purpose, otherwise the bot answers its own replies. |
| Product photos vanish | They live in the `images_data` volume; `docker compose down -v` deletes it. |

---

## 📄 License

MIT License. See [LICENSE](LICENSE).

---

## 👤 Author

**Rafael** · [ReyesXTech](https://github.com/ReyesXTech)

<p align="center">
  <sub>Built with ❤️ using Angular, .NET, n8n and Docker</sub>
</p>
