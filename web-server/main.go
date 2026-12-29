// Command webserver serves the Connexia website, dashboard and admin panel. It
// stores nothing: API requests are forwarded to a sync server.
package main

import (
	"cmp"
	"log"
	"net/http"
	"os"
	"time"

	"connexia/webserver/gateway"
	"connexia/webserver/web"
)

func main() {
	port := cmp.Or(os.Getenv("PORT"), "8048")
	api, err := gateway.ParseURL(cmp.Or(os.Getenv("SYNC_API_URL"), "http://localhost:8047"))
	if err != nil {
		log.Fatalf("SYNC_API_URL: %v", err)
	}

	log.Printf("Connexia web server listening on http://0.0.0.0:%s, sync server at %s", port, api)
	server := &http.Server{
		Addr:              ":" + port,
		Handler:           gateway.Handler(api, web.Handler(gateway.Stats(api))),
		ReadHeaderTimeout: 10 * time.Second,
	}
	log.Fatal(server.ListenAndServe())
}
