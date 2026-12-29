// Command syncserver serves the Connexia sync API and nothing else. The website
// and dashboard are in ../web-server.
package main

import (
	"log"
	"net/http"

	"connexia/syncserver/api"
	"connexia/syncserver/internal/config"
)

func main() {
	pages := http.Handler(http.HandlerFunc(api.NotFound))
	if config.WebsiteURL != "" {
		site, err := api.RedirectToSite(config.WebsiteURL)
		if err != nil {
			log.Fatalf("WEBSITE_URL: %v", err)
		}
		log.Printf("Page visits redirect to %s", config.WebsiteURL)
		pages = site
	}
	log.Fatal(api.Run(pages))
}
