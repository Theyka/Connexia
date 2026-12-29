package main

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/coder/websocket"

	"connexia/syncserver/api"
	"connexia/webserver/gateway"
	"connexia/webserver/web"
)

// startSplit runs the sync server and the web server as two apps, the way they
// are deployed on connexia.run.
func startSplit(t *testing.T) (sync, site *httptest.Server) {
	t.Helper()
	pages, err := api.RedirectToSite("https://connexia.run/")
	if err != nil {
		t.Fatal(err)
	}
	sync = httptest.NewServer(api.Handler(pages))
	t.Cleanup(sync.Close)
	target, err := gateway.ParseURL(sync.URL)
	if err != nil {
		t.Fatal(err)
	}
	site = httptest.NewServer(gateway.Handler(target, web.Handler(gateway.Stats(target))))
	t.Cleanup(site.Close)
	return sync, site
}

func fetch(t *testing.T, url string) *http.Response {
	t.Helper()
	client := http.Client{CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	res, err := client.Get(url)
	if err != nil {
		t.Fatal(err)
	}
	res.Body.Close()
	return res
}

func TestSyncAppRedirectsPagesOnly(t *testing.T) {
	sync, _ := startSplit(t)
	for path, want := range map[string]string{
		"/":              "https://connexia.run/",
		"/docs/sync":     "https://connexia.run/docs/sync",
		"/login?a=1&b=2": "https://connexia.run/login?a=1&b=2",
		"/dashboard":     "https://connexia.run/dashboard",
		"/robots.txt":    "https://connexia.run/robots.txt",
	} {
		res := fetch(t, sync.URL+path)
		if res.StatusCode != 301 || res.Header.Get("Location") != want {
			t.Errorf("%s: %d to %q, want 301 to %q", path, res.StatusCode, res.Header.Get("Location"), want)
		}
	}
	for path, want := range map[string]int{"/api/health": 200, "/api/public/stats": 200, "/api/sync": 401, "/api/nope": 404} {
		if got := fetch(t, sync.URL+path).StatusCode; got != want {
			t.Errorf("%s: status %d, want %d", path, got, want)
		}
	}
}

func TestWebsiteAppServesPagesAndForwardsAPI(t *testing.T) {
	sync, site := startSplit(t)
	for path, want := range map[string]int{
		"/": 200, "/docs": 200, "/docs/": 301, "/login": 200, "/dashboard": 200, "/admin": 200, "/nope": 404,
		"/api/public/stats": 200, "/api/sync": 401, "/api/nope": 404,
	} {
		if got := fetch(t, site.URL+path).StatusCode; got != want {
			t.Errorf("%s: status %d, want %d", path, got, want)
		}
	}

	sync.Close()
	for path, want := range map[string]int{"/": 200, "/api/health": 200, "/api/sync": 502} {
		if got := fetch(t, site.URL+path).StatusCode; got != want {
			t.Errorf("sync down, %s: status %d, want %d", path, got, want)
		}
	}
}

// Rate limits must count visitors, not the website app as a single visitor.
func TestWebsiteAppKeepsVisitorIP(t *testing.T) {
	_, site := startSplit(t)
	status := func(ip string) int {
		req, _ := http.NewRequest(http.MethodPost, site.URL+"/api/login", strings.NewReader("not json"))
		req.Header.Set("X-Forwarded-For", ip)
		res, err := http.DefaultClient.Do(req)
		if err != nil {
			t.Fatal(err)
		}
		res.Body.Close()
		return res.StatusCode
	}
	for range 10 {
		status("203.0.113.1")
	}
	if got := status("203.0.113.1"); got != 429 {
		t.Errorf("11th login from one visitor: status %d, want 429", got)
	}
	if got := status("203.0.113.2"); got != 400 {
		t.Errorf("first login from another visitor: status %d, want 400", got)
	}
}

func TestWebsiteAppForwardsWebSSH(t *testing.T) {
	_, site := startSplit(t)
	dial := func(origin string) (*websocket.Conn, error) {
		conn, _, err := websocket.Dial(context.Background(), site.URL+"/api/relay?host=example.com&port=22", &websocket.DialOptions{
			Subprotocols: []string{"connexia-relay", "token.invalid"},
			HTTPHeader:   http.Header{"Origin": {origin}},
		})
		return conn, err
	}

	conn, err := dial(site.URL)
	if err != nil {
		t.Fatalf("same-origin WebSocket refused: %v", err)
	}
	defer conn.CloseNow()
	if _, _, err := conn.Read(context.Background()); websocket.CloseStatus(err) != 4401 {
		t.Errorf("invalid session closed with %v, want 4401", err)
	}

	if conn, err := dial("https://evil.example"); err == nil {
		conn.CloseNow()
		t.Error("WebSocket from another site was accepted")
	}
}

func TestAllInOneServesEverything(t *testing.T) {
	app := httptest.NewServer(api.Handler(web.Handler(stats)))
	defer app.Close()
	for path, want := range map[string]int{
		"/": 200, "/docs": 200, "/login": 200, "/dashboard": 200, "/nope": 404, "/favicon.ico": 200,
		"/api/health": 200, "/api/sync": 401, "/api/nope": 404,
	} {
		if got := fetch(t, app.URL+path).StatusCode; got != want {
			t.Errorf("%s: status %d, want %d", path, got, want)
		}
	}
}

func TestBadAddressesAreRefused(t *testing.T) {
	for _, bad := range []string{"connexia.run", "sync:8047", "ftp://x", "http://"} {
		if _, err := gateway.ParseURL(bad); err == nil {
			t.Errorf("SYNC_API_URL %q accepted", bad)
		}
		if _, err := api.RedirectToSite(bad); err == nil {
			t.Errorf("WEBSITE_URL %q accepted", bad)
		}
	}
}
