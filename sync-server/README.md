# Connexia sync server

Zero-knowledge sync backend for the Connexia app. It stores only an
encrypted snapshot per user plus an scrypt password hash used to verify
logins — it can never read your hosts, passwords or SSH keys.

It serves only the API under `/api/`. The website, dashboard and admin panel are
in [`web-server`](../web-server/README.md). To host Connexia yourself, the
[all-in-one server](../all-in-one/README.md) has both in one program.

Written in Go. Storage is pluggable: PostgreSQL when `DATABASE_URL` is set,
otherwise a pure-Go SQLite file in `DATA_DIR`. On first boot any legacy
`data/` JSON directory is migrated into the database automatically. It is a
drop-in replacement for the original Node.js server (same endpoints).

## Official instance

The default builds of the app point at `https://sync.connexia.run`. Anyone
can use it for free; self-hosting is fully supported and recommended for
teams or anyone who wants full control.

## Run

```bash
go build -o syncserver .   # produces a static-ish binary, run anywhere
./syncserver
```

Listens on `http://0.0.0.0:8047` (override with `PORT=9000 ./syncserver`).
Without `DATABASE_URL`, data is stored in a SQLite file in `./data` (override
with `DATA_DIR=/path ./syncserver`).

## Project structure

```
main.go                      Startup
api/                         Route table; also used by the all-in-one server
internal/
  config/                    Environment variables, SMTP config, limits
  model/                     Shared domain types (User, Blob, Team, ...)
  cryptoutil/                scrypt hashing, random IDs, TOTP (RFC 6238)
  email/                     SMTP delivery + verification codes
  ratelimit/                 Per-IP fixed-window rate limiting
  httpx/                     JSON request/response helpers
  store/                     Persistence (PostgreSQL / SQLite) + tests
  state/                     Hot in-memory dataset + persistence helpers
  auth/                      Register / login / verify / 2FA / account handlers
  syncapi/                   Encrypted snapshot sync handlers
  teams/                     Workspace (team) API + audit log
  admin/                     Admin + public stats endpoints
```

## Docker / Coolify

The included `Dockerfile` builds a small static image (multi-stage, runs as a
non-root user, `HEALTHCHECK` on `/api/health`):

```bash
docker build -t syncserver .
docker run -d --name syncserver -p 8047:8047 -v sync-data:/data -e SMTP_HOST=... syncserver
```

To deploy in [Coolify](https://coolify.io), with the repo pushed to GitHub:

1. **New Resource → Public/Private Repository** (private needs the GitHub App
   linked) and pick the `Connexia` repo.
2. Build pack **Dockerfile**, with **Base Directory** `/sync-server`.
3. **Ports** — expose container port `8047`.
4. **Storage** — add a volume mounted at `/data` (the container already sets
   `DATA_DIR=/data`). Only needed for the SQLite fallback; when using
   PostgreSQL the data lives in the database resource.
5. **Database** (optional but recommended) — add a **PostgreSQL** resource,
   then set `DATABASE_URL` to its connection string. To use **PgBouncer**
   (Coolify's Postgres offers it on its own port), paste the PgBouncer
   connection string — the server pools connections through it transparently.
   No `DATABASE_URL` → SQLite is used automatically.
6. **Environment Variables** — set `WEBSITE_URL` to your website so people who
   open this domain in a browser end up there, and add the SMTP settings from the table below so
   verification emails actually send (without them, codes only print to the
   server log).
7. **Domains** — add `sync.connexia.run`, let Coolify issue the Let's Encrypt
   certificate (point the domain's A record at your Coolify server first).
8. **Container name** — under **Advanced → Container naming** choose
   **Consistent name** and set it to `connexia-sync`. The web server reaches
   this one at `http://connexia-sync:8047`.
9. **Watch Paths** (optional) — `sync-server/**`, so changes elsewhere in the
   repo don't restart sync.
10. **Deploy** — the container's healthcheck then shows up in Coolify's UI.

Only ever run **one** sync server per database. It keeps accounts and snapshots
in memory, so a second one would overwrite its changes. The fixed container name
helps here too, because it turns off rolling updates, which briefly run two.

## Endpoints

| Method | Path            | Body                     | Purpose                         |
|--------|-----------------|--------------------------|---------------------------------|
| POST   | /api/register   | `{ email, password }`    | Create an account (the first account on a fresh server becomes the admin) |
| POST   | /api/login      | `{ email, password }`    | Get a session token (30 days)   |
| GET    | /api/sync       | (Bearer token)           | Fetch `{ revision, blob, updatedAt }` |
| POST   | /api/sync       | `{ revision, blob }`     | Store the next revision (409 on conflict) |
| GET    | /api/health     | —                        | Liveness check                  |
| GET    | /api/setup/status | —                      | `{ adminExists }` — tells the client whether to offer a first-run admin registration |
| POST   | /api/account/delete | (Bearer token)        | Permanently delete the account, its sessions and its snapshot |
| GET    | /api/admin/users   | (admin Bearer token)   | `{ users, me, workspaces }`: all accounts with their last sync, your own account ID and the number of team workspaces (admin only) |
| POST   | /api/admin/users/delete | (admin Bearer token, `{ id }`) | Delete any account (admin only; the last admin cannot be removed) |
| POST   | /api/admin/users/role | (admin Bearer token, `{ id, isAdmin }`) | Promote/demote an admin (admin only) |

Plus email verification (`/api/verify-email`, `/api/resend-verification`),
TOTP 2FA (`/api/enable-2fa`, `/api/confirm-2fa`, `/api/disable-2fa`,
`/api/login/2fa`) and account status (`/api/account`). The public stats
endpoint is `GET /api/public/stats`.

## Rate limits

Per-IP fixed-window limits (in-memory, reset on restart):

| Endpoint            | Limit            |
|---------------------|------------------|
| `/api/register`     | 10 per hour      |
| `/api/login`        | 10 per minute    |
| `/api/login/2fa`    | 10 per minute    |
| `/api/verify-email` | 10 per minute    |
| `/api/resend-verification` | 5 per minute |
| `/api/sync` (POST)  | 120 per minute   |

Requests over the limit get `429 too many requests`. The verification-code
resend is additionally limited to one per minute per account.

## Configuration

All options are environment variables (see [`.env.example`](.env.example) —
documentation only, the server does not load a dotenv file).

| Variable     | Default              | Purpose                              |
|--------------|----------------------|--------------------------------------|
| `PORT`       | `8047`               | Listen port                          |
| `DATA_DIR`   | `./data`             | Data directory (SQLite fallback lives here) |
| `DATABASE_URL` | *(none)*           | PostgreSQL connection string. Set it to use Postgres (optionally via Coolify's PgBouncer URL); unset → SQLite |
| `SERVER_NAME`| `Connexia Sync Server`| Name returned by `/api/public/stats` |
| `WEBSITE_URL` | *(none)*           | Where to redirect people who open this server in a browser. Unset, they get a 404 |
| `SMTP_HOST`  | *(none)*             | SMTP relay for verification emails. Without it, codes are logged to the console (local testing only) |
| `SMTP_PORT`  | `587` (`465` if `SMTP_SECURE=true`) | SMTP port            |
| `SMTP_SECURE`| `false`              | Use implicit TLS on 465              |
| `SMTP_USER`  | *(none)*             | SMTP username (AUTH PLAIN)           |
| `SMTP_PASS`  | *(none)*             | SMTP password                        |
| `SMTP_FROM`  | `Connexia <noreply@connexia.local>` | From address        |

## Admin account

Admin actions need an **admin account** (no secret token). The `/admin` page of
the web server uses the API below.

- **Fresh server** — `/admin` shows a first-run registration form. The
  account created there (or the very first account via `/api/register`) is
  promoted to admin automatically and is trusted immediately (admin accounts
  skip email verification). Clients can check `GET /api/setup/status` →
  `{ "adminExists": bool }` to detect this state.
- **After setup** — `/admin` requires signing in as the admin account, then
  shows an overview (account growth, sync activity, 2FA use, storage and
  anything that needs attention), a searchable account list with actions to
  **delete an account** and **promote / demote** admins, and the server
  settings. Admins with 2FA enter their code here too. The last admin can never be deleted or demoted. The admin
  API is `GET /api/admin/users` plus `POST /api/admin/users/delete` and
  `POST /api/admin/users/role`, all with the admin account's session token
  as a `Bearer` header.

## Exposing it

- **Local network (phone + PC at home):** point the app at
  `http://<your-pc-ip>:8047`. Add a firewall rule for port 8047.
- **Over the internet:** put it behind a reverse proxy with TLS, e.g.
  Caddy:
  ```
  sync.example.com {
      reverse_proxy 127.0.0.1:8047
  }
  ```
  then use `https://sync.example.com` in the app.

## Backups

- **SQLite:** stop the server and copy the `data/` directory (or back up the
  `sync.db` file — WAL mode, safe to snapshot with the `-wal`/`-shm` files).
- **PostgreSQL:** use the standard `pg_dump` (or your Coolify Postgres
  resource's snapshot/backup settings).

## Security notes

- Passwords are never sent to the server in plaintext form that is
  recoverable: the server keeps only an scrypt hash.
- The snapshot is AES-256-GCM encrypted with a key derived from the
  password (PBKDF2-HMAC-SHA256, 100 000 iterations) — the server only
  stores the ciphertext.
- Sessions are bearer tokens valid for 30 days. Use HTTPS if the server
  is reachable from untrusted networks.