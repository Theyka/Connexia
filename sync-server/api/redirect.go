package api

import (
	"fmt"
	"net/http"
	"net/url"
	"strings"

	"connexia/syncserver/internal/httpx"
)

func NotFound(w http.ResponseWriter, r *http.Request) {
	httpx.SendError(w, http.StatusNotFound, "not found")
}

// RedirectToSite sends page visits to the same path on the website.
func RedirectToSite(website string) (http.Handler, error) {
	site, err := url.Parse(strings.TrimRight(website, "/"))
	if err != nil {
		return nil, err
	}
	if (site.Scheme != "http" && site.Scheme != "https") || site.Host == "" {
		return nil, fmt.Errorf("%q is not a full http:// or https:// address", website)
	}
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet && r.Method != http.MethodHead {
			NotFound(w, r)
			return
		}
		to := site.String() + r.URL.EscapedPath()
		if r.URL.RawQuery != "" {
			to += "?" + r.URL.RawQuery
		}
		http.Redirect(w, r, to, http.StatusMovedPermanently)
	}), nil
}
