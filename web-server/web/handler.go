package web

import (
	"net/http"
	"os"
)

// serverName is shown in the admin panel.
var serverName = func() string {
	if v := os.Getenv("SERVER_NAME"); v != "" {
		return v
	}
	return "Connexia Sync Server"
}()

// Stats are the sync server's numbers shown on the home page. The JSON names
// match its /api/public/stats answer.
type Stats struct {
	Uptime    string `json:"uptime"`
	Users     int    `json:"users"`
	Snapshots int    `json:"snapshots"`
	BlobBytes int64  `json:"blobBytes"`
}

// Handler serves the website, the dashboard and the admin panel. Their scripts
// expect the sync API under /api/ on the same address, which is up to the
// caller to provide.
func Handler(stats func() Stats) http.Handler {
	mux := http.NewServeMux()
	page := publicPageHandler(stats)

	for _, p := range publicPages {
		if p.Path == "/" {
			continue // served by the fallback below
		}
		mux.HandleFunc(p.Path, page)
		mux.Handle(p.Path+"/{$}", http.RedirectHandler(p.Path, http.StatusMovedPermanently))
	}
	mux.HandleFunc("/", page) // also the 404 page

	mux.HandleFunc("/login", handleLogin)
	mux.HandleFunc("/register", handleRegister)
	mux.HandleFunc("/account", handleAccount)
	mux.HandleFunc("/dashboard", handleDashboard)
	mux.HandleFunc("/admin", handleAdmin)

	mux.HandleFunc("/assets/", handleAsset)
	mux.HandleFunc("/favicon.ico", handleFavicon)
	mux.HandleFunc("/robots.txt", handleRobots)
	mux.HandleFunc("/sitemap.xml", handleSitemap)
	return mux
}
