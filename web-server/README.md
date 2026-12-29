# Connexia web server

The website, web dashboard and admin panel at `https://connexia.run`. It stores
nothing: requests to `/api/` are forwarded to a [sync server](../sync-server/README.md).

To host Connexia yourself, use the [all-in-one server](../all-in-one/README.md)
instead, which includes these pages.

## Run

Start a sync server first, then:

```bash
go run .    # http://localhost:8048
```

| Variable       | Default                 | Purpose                         |
|----------------|-------------------------|---------------------------------|
| `SYNC_API_URL` | `http://localhost:8047` | Address of the sync server      |
| `PORT`         | `8048`                  | Listen port                     |
| `SERVER_NAME`  | `Connexia Sync Server`  | Name shown in the admin panel   |

Pages, styles and screenshots are built into the program, so restart it after
an edit.

## Structure

```
main.go                Settings and startup
gateway/               Forwards /api/, including the web SSH WebSocket
httpx/                 JSON responses
web/                   Pages and their handlers
  pages.go             List of public pages
  demo.go              Made-up hosts in the app previews (partials/app.html)
  templates/           HTML (partials/, pages/) and robots.txt, sitemap.xml
  static/              CSS, scripts, images; served from /assets/
webssh/                SSH client for the browser; build.sh compiles it to WASM
```

## Pages

- `/`, `/termius-alternative`, `/self-hosted`, `/android`, `/remote-desktop`
- `/docs`, `/docs/install`, `/docs/sync`, `/docs/self-hosting`, `/docs/api`
- `/register`, `/login`, `/account`, `/dashboard`
- `/admin`: accounts, roles and server settings, for admin accounts. On a fresh
  sync server it shows a form to create the first admin.
- `/robots.txt`, `/sitemap.xml`

To add a public page, add an entry to `publicPages` in `web/pages.go` and a
template in `web/templates/pages/`. Its route, search tags and sitemap entry
follow from that. Search engines are always pointed at `https://connexia.run`.

Screenshots go in `web/static/img/shots/` as `.png` or `.jpg`. A page shows each
one as soon as its file exists: `hosts`, `terminal`, `sftp`, `remote-desktop`,
`android-hosts`, `android-terminal`, `android-remote`.

## Deploy on Coolify

1. Create an application from this repository, on the same server and
   destination as the sync server.
2. Build pack **Dockerfile**, Base Directory `/web-server`, port `8048`.
3. Set `SYNC_API_URL` to the sync server's internal address, for example
   `http://connexia-sync:8047` (see the sync server's README for its name).
   Over its public address a proxy in between may hide visitors' IPs, and they
   would share one rate limit.
4. Add the domain and deploy. No database or storage is needed.
5. Optional: set **Watch Paths** to `web-server/**`.
