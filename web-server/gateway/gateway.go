// Package gateway connects the web server to a sync server that runs elsewhere.
package gateway

import (
	"encoding/json"
	"fmt"
	"log"
	"net/http"
	"net/http/httputil"
	"net/url"
	"strings"
	"sync"
	"time"

	"connexia/webserver/httpx"
	"connexia/webserver/web"
)

const (
	statsTTL     = 30 * time.Second
	statsTimeout = 2 * time.Second
)

// ParseURL checks an http(s) base URL and drops its trailing slash.
func ParseURL(raw string) (*url.URL, error) {
	u, err := url.Parse(strings.TrimRight(strings.TrimSpace(raw), "/"))
	if err != nil {
		return nil, err
	}
	if (u.Scheme != "http" && u.Scheme != "https") || u.Host == "" {
		return nil, fmt.Errorf("%q is not a full http:// or https:// address", raw)
	}
	return u, nil
}

// Handler sends /api/ to the sync server at api and everything else to pages.
func Handler(api *url.URL, pages http.Handler) http.Handler {
	mux := http.NewServeMux()
	mux.Handle("/", pages)
	mux.HandleFunc("/api/", Proxy(api))
	// Answered here, so the website stays up while the sync server restarts.
	mux.HandleFunc("/api/health", func(w http.ResponseWriter, r *http.Request) {
		httpx.SendJSON(w, http.StatusOK, map[string]any{"ok": true, "time": time.Now().UTC().Format(time.RFC3339)})
	})
	return mux
}

// Proxy forwards API requests, including the web SSH WebSocket, to the sync
// server at target.
func Proxy(target *url.URL) http.HandlerFunc {
	proxy := &httputil.ReverseProxy{
		Rewrite: func(pr *httputil.ProxyRequest) {
			pr.SetURL(target)
			// Rate limits are per visitor, so keep the addresses added so far.
			pr.Out.Header["X-Forwarded-For"] = pr.In.Header["X-Forwarded-For"]
			pr.SetXForwarded()
			// The relay only accepts same-origin WebSockets. A request that was
			// same-origin here must still be after the host changes; any other
			// origin is passed on as it is and refused there.
			if o, err := url.Parse(pr.In.Header.Get("Origin")); err == nil && o.Host != "" && strings.EqualFold(o.Host, pr.In.Host) {
				pr.Out.Header.Set("Origin", target.Scheme+"://"+target.Host)
			}
		},
		ErrorHandler: func(w http.ResponseWriter, r *http.Request, err error) {
			log.Printf("sync server request %s failed: %v", r.URL.Path, err)
			httpx.SendError(w, http.StatusBadGateway, "The sync server can't be reached right now. Try again in a moment.")
		},
	}
	return func(w http.ResponseWriter, r *http.Request) {
		if strings.EqualFold(r.Host, target.Host) {
			httpx.SendError(w, http.StatusLoopDetected, "SYNC_API_URL points back to this app")
			return
		}
		proxy.ServeHTTP(w, r)
	}
}

// Stats returns a function that reads the sync server's public stats, keeping
// the last answer while it is fresh or the server can't be reached.
func Stats(target *url.URL) func() web.Stats {
	var (
		mu      sync.Mutex
		last    web.Stats
		checked time.Time
		client  = &http.Client{Timeout: statsTimeout}
	)
	return func() web.Stats {
		mu.Lock()
		defer mu.Unlock()
		if time.Since(checked) < statsTTL {
			return last
		}
		checked = time.Now()
		res, err := client.Get(target.String() + "/api/public/stats")
		if err != nil {
			log.Printf("reading sync server stats: %v", err)
			return last
		}
		defer res.Body.Close()
		var fresh web.Stats
		if res.StatusCode != http.StatusOK || json.NewDecoder(res.Body).Decode(&fresh) != nil {
			log.Printf("reading sync server stats: unexpected answer (status %d)", res.StatusCode)
			return last
		}
		last = fresh
		return last
	}
}
