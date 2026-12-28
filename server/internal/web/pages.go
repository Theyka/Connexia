package web

import (
	"fmt"
	"html/template"
	"image"
	_ "image/jpeg"
	_ "image/png"
	"io/fs"
	"net/http"
	texttemplate "text/template"

	"connexia/syncserver/internal/admin"
)

// publicPage is a page meant for search engines. Routes, SEO tags and the
// sitemap all come from publicPages: to add a page, add an entry here and a
// template in templates/pages.
type publicPage struct {
	Path        string
	Template    string
	Section     string // highlighted entry in the header
	Title       string
	Description string
}

var publicPages = []publicPage{
	{
		Path:        "/",
		Template:    "home",
		Section:     "home",
		Title:       "Connexia: Free Open-Source SSH, SFTP, RDP & VNC Client",
		Description: "Free, open-source SSH client for Windows, macOS, Linux and Android. SFTP, RDP and VNC, live server metrics and end-to-end encrypted sync in one app.",
	},
	{
		Path:        "/termius-alternative",
		Template:    "termius-alternative",
		Title:       "Free, Open-Source Termius Alternative | Connexia",
		Description: "Connexia and Termius compared: price, sync, self-hosting, RDP and VNC, team sharing, and when Termius is still the better choice.",
	},
	{
		Path:        "/self-hosted",
		Template:    "self-hosted",
		Title:       "Self-Hosted SSH Client With Encrypted Sync | Connexia",
		Description: "Sync SSH hosts, keys and snippets through your own server. One Docker container or binary, SQLite or PostgreSQL, end-to-end encrypted, free.",
	},
	{
		Path:        "/android",
		Template:    "android",
		Title:       "Free SSH Client for Android With RDP and VNC | Connexia",
		Description: "Open SSH terminals, SFTP, tunnels and RDP or VNC desktops from an Android phone, with your hosts and keys synced from your computer. Free, open source.",
	},
	{
		Path:        "/remote-desktop",
		Template:    "remote-desktop",
		Title:       "RDP and VNC Client With SSH Built In | Connexia",
		Description: "Open Windows desktops over RDP and other machines over VNC, in tabs next to your SSH terminals. Free for Windows, macOS, Linux and Android.",
	},
	{
		Path:        "/docs",
		Template:    "docs",
		Section:     "docs",
		Title:       "Connexia Documentation",
		Description: "Guides for Connexia: install the app, sync your hosts between devices, run your own sync server, and look up API endpoints and settings.",
	},
	{
		Path:        "/docs/install",
		Template:    "docs-install",
		Section:     "docs",
		Title:       "Install on Windows, macOS, Linux & Android | Connexia Docs",
		Description: "How to install Connexia on Windows, macOS, Linux and Android, including how to get past the macOS Gatekeeper warning on first launch.",
	},
	{
		Path:        "/docs/sync",
		Template:    "docs-sync",
		Section:     "docs",
		Title:       "Accounts and Encrypted Sync | Connexia Docs",
		Description: "Set up sync in Connexia, turn on two-factor sign-in, and see how your hosts, keys and passwords are encrypted before they leave your device.",
	},
	{
		Path:        "/docs/self-hosting",
		Template:    "docs-self-hosting",
		Section:     "docs",
		Title:       "Self-Host the Sync Server With Docker | Connexia Docs",
		Description: "Run your own Connexia sync server as a binary, with Docker or on Coolify. Covers first admin setup, HTTPS with Caddy, and backups.",
	},
	{
		Path:        "/docs/api",
		Template:    "docs-api",
		Section:     "docs",
		Title:       "Sync Server API and Configuration | Connexia Docs",
		Description: "Reference for the Connexia sync server: every API endpoint, how requests are authenticated, and the environment variables that configure it.",
	},
}

var sitemapTmpl = texttemplate.Must(texttemplate.New("sitemap").Parse(mustTemplateFile("templates/seo/sitemap.xml")))

// PublicPaths lists the paths HandlePublicPage answers.
func PublicPaths() []string {
	paths := make([]string, len(publicPages))
	for i, p := range publicPages {
		paths[i] = p.Path
	}
	return paths
}

func HandlePublicPage(w http.ResponseWriter, r *http.Request) {
	for _, p := range publicPages {
		if p.Path != r.URL.Path {
			continue
		}
		data := pageData{
			Path:        p.Path,
			Current:     p.Section,
			Name:        admin.ServerName,
			Title:       p.Title,
			Description: p.Description,
			Canonical:   siteURL + p.Path,
		}
		if p.Path == "/" {
			renderPage(w, p.Template, homeData{pageData: data, Stats: admin.CollectStats()})
			return
		}
		renderPage(w, p.Template, data)
		return
	}
	HandleNotFound(w, r)
}

// shot renders the screenshot static/img/shots/<name>.png (or .jpg). It renders
// nothing until that file exists, so a page never shows a broken image.
func shot(files fs.FS, name, alt string) template.HTML {
	for _, ext := range []string{".png", ".jpg"} {
		path := "img/shots/" + name + ext
		f, err := files.Open(path)
		if err != nil {
			continue
		}
		size, _, err := image.DecodeConfig(f)
		f.Close()
		if err != nil {
			continue
		}
		return template.HTML(fmt.Sprintf(
			`<figure class="lp-figure"><img src="/assets/%s" width="%d" height="%d" loading="lazy" alt="%s"></figure>`,
			template.HTMLEscapeString(path), size.Width, size.Height, template.HTMLEscapeString(alt)))
	}
	return ""
}
