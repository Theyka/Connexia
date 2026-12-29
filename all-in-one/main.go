// Command allinone runs the sync server and the web server as one program, for
// people who host Connexia themselves.
package main

import (
	"log"

	"connexia/syncserver/api"
	"connexia/webserver/web"
)

func main() {
	log.Fatal(api.Run(web.Handler(stats)))
}

func stats() web.Stats {
	s := api.Stats()
	return web.Stats{Uptime: s.Uptime, Users: s.Users, Snapshots: s.Snapshots, BlobBytes: s.BlobBytes}
}
