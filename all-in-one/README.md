# Connexia all-in-one server

The [sync server](../sync-server/README.md) and the
[web server](../web-server/README.md) in one program, for hosting Connexia
yourself. The `connexia-server-*` downloads on the releases page are built from
this folder.

```bash
cd all-in-one
go build -o connexia-server . && ./connexia-server
```

Or with Docker, from the repository root:

```bash
docker build -f all-in-one/Dockerfile -t connexia-server .
docker run -d --name connexia-server -p 8047:8047 -v connexia-data:/data connexia-server
```

On Coolify, use the **Dockerfile** build pack with Base Directory `/` and
Dockerfile Location `/all-in-one/Dockerfile`, port `8047`, and a volume at
`/data`.

Open `http://<your-server>:8047/admin` to create the first account, which
becomes the admin. Settings, HTTPS and backups work as described in the
[sync server's README](../sync-server/README.md); `WEBSITE_URL` is not used here.
