package web

import (
	"bytes"
	"image"
	"image/png"
	"net/http"
	"net/http/httptest"
	"regexp"
	"strings"
	"testing"
	"testing/fstest"
)

var page = publicPageHandler(func() Stats { return Stats{} })

func get(h http.HandlerFunc, url string) *httptest.ResponseRecorder {
	w := httptest.NewRecorder()
	h(w, httptest.NewRequest(http.MethodGet, url, nil))
	return w
}

// Every host serves these pages, but only connexia.run should be indexed.
func TestPublicPagesPointToOfficialSite(t *testing.T) {
	sitemap := get(handleSitemap, "/sitemap.xml").Body.String()
	seen := map[string]string{}
	for _, p := range publicPages {
		w := get(page, "https://sync.example.com"+p.Path)
		body := w.Body.String()
		if w.Code != 200 {
			t.Errorf("%s: status %d", p.Path, w.Code)
		}
		for _, want := range []string{
			`<link rel="canonical" href="https://connexia.run` + p.Path + `">`,
			`<meta property="og:url" content="https://connexia.run` + p.Path + `">`,
			`<meta name="description" content="`,
			"<h1",
			"</html>",
		} {
			if strings.Count(body, want) != 1 {
				t.Errorf("%s: want exactly one %q", p.Path, want)
			}
		}
		if strings.Contains(body, "noindex") {
			t.Errorf("%s must be indexable", p.Path)
		}
		if !strings.Contains(sitemap, "<loc>https://connexia.run"+p.Path+"</loc>") {
			t.Errorf("%s missing from the sitemap", p.Path)
		}
		// Search results cut off longer text.
		if len(p.Title) > 65 || len(p.Description) > 160 {
			t.Errorf("%s: title is %d and description %d characters", p.Path, len(p.Title), len(p.Description))
		}
		for _, text := range []string{p.Title, p.Description} {
			if other, dup := seen[text]; dup {
				t.Errorf("%s and %s share %q", p.Path, other, text)
			}
			seen[text] = p.Path
		}
	}
}

// Links between pages must lead to a real page and, with #anchor, to an
// element on it.
func TestInternalLinksResolve(t *testing.T) {
	href := regexp.MustCompile(`href="(/[^"#]*)?(?:#([^"]+))?"`)
	other := map[string]bool{"/login": true, "/register": true, "/account": true, "/dashboard": true}
	bodies := map[string]string{}
	for _, p := range publicPages {
		bodies[p.Path] = get(page, p.Path).Body.String()
	}
	for from, body := range bodies {
		for _, m := range href.FindAllStringSubmatch(body, -1) {
			path, anchor := m[1], m[2]
			if strings.HasPrefix(path, "/assets/") || other[path] {
				continue
			}
			if path == "" {
				path = from
			}
			target, ok := bodies[path]
			if !ok {
				t.Errorf("%s links to missing page %s", from, path)
			} else if anchor != "" && !strings.Contains(target, `id="`+anchor+`"`) {
				t.Errorf("%s links to missing section %s#%s", from, path, anchor)
			}
		}
	}
}

// The documentation used to be one page. Its section links are still out there.
func TestOldDocsAnchorsStillExist(t *testing.T) {
	body := get(page, "/docs").Body.String()
	for _, id := range []string{
		"install", "windows", "macos", "linux", "android", "sync", "self-host",
		"server-binary", "server-docker", "server-coolify", "server-expose", "endpoints", "config",
	} {
		if strings.Count(body, `id="`+id+`"`) != 1 {
			t.Errorf("/docs#%s is gone", id)
		}
	}
}

func TestPrivatePagesAreNoindex(t *testing.T) {
	for name, h := range map[string]http.HandlerFunc{
		"login": handleLogin, "register": handleRegister, "account": handleAccount,
		"admin": handleAdmin, "dashboard": handleDashboard, "not found": handleNotFound,
	} {
		if !strings.Contains(get(h, "/").Body.String(), `content="noindex, nofollow"`) {
			t.Errorf("%s page is missing noindex", name)
		}
	}
}

func TestNotFoundIsHTML404(t *testing.T) {
	w := get(page, "/nope")
	if w.Code != 404 || !strings.HasPrefix(w.Header().Get("Content-Type"), "text/html") {
		t.Fatalf("got %d %s", w.Code, w.Header().Get("Content-Type"))
	}
}

func TestSharedImagesExist(t *testing.T) {
	if w := get(handleFavicon, "/favicon.ico"); w.Code != 200 {
		t.Errorf("favicon.ico: %d", w.Code)
	}
	if w := get(handleAsset, "/assets/img/og.png"); w.Code != 200 {
		t.Errorf("og.png: %d", w.Code)
	}
}

func TestShotAppearsOnceTheFileExists(t *testing.T) {
	var img bytes.Buffer
	if err := png.Encode(&img, image.NewGray(image.Rect(0, 0, 40, 20))); err != nil {
		t.Fatal(err)
	}
	files := fstest.MapFS{"img/shots/hosts.png": {Data: img.Bytes()}}
	got := string(shot(files, "hosts", `The "hosts" list`))
	for _, want := range []string{`src="/assets/img/shots/hosts.png"`, `width="40" height="20"`, `alt="The &#34;hosts&#34; list"`} {
		if !strings.Contains(got, want) {
			t.Errorf("missing %s in %s", want, got)
		}
	}
	if got := shot(files, "sftp", "SFTP"); got != "" {
		t.Errorf("a missing screenshot rendered %q", got)
	}
}
