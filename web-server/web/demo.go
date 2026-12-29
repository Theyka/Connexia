package web

import (
	"html/template"
	"strings"
)

// demoHost is a made-up host in the app previews. The cards and rows showing it
// follow lib/ui/screens/hosts_screen.dart.
type demoHost struct {
	Name, Login string
	Icon        string // see logo
	Color       string
	Protocol    string
	Tags        string
	Seen        string // when it isn't connected
	Connected   bool
	Favorite    bool
}

var demoHosts = []demoHost{
	{Name: "web-01", Login: "deploy@10.0.1.21", Icon: "ubuntu", Color: "#eb5522", Protocol: "SSH", Tags: "web", Connected: true, Favorite: true},
	{Name: "db-primary", Login: "admin@10.0.2.5", Icon: "redhat", Color: "#d0045c", Protocol: "SSH", Tags: "postgres", Connected: true, Favorite: true},
	{Name: "win-build", Login: "builder@10.0.4.12", Icon: "windows", Color: "#4590f0", Protocol: "RDP", Tags: "ci", Connected: true},
	{Name: "api-gateway", Login: "deploy@10.0.1.10", Icon: "debian", Color: "#eb5522", Protocol: "SSH", Tags: "api", Seen: "Yesterday"},
	{Name: "backup-nas", Login: "admin@192.168.1.5", Icon: "freebsd", Color: "#7f5cf0", Protocol: "SSH", Tags: "backup", Seen: "2 days ago"},
	{Name: "staging-api", Login: "deploy@10.0.9.8", Icon: "fedora", Color: "#4590f0", Protocol: "SSH", Tags: "api", Seen: "Yesterday"},
}

// logo is the icon the app shows for an operating system.
func logo(os string) template.HTML {
	return template.HTML(`<svg class="ico ico-fill" aria-hidden="true"><use href="/assets/img/app-icons.svg#fa-` +
		template.HTMLEscapeString(strings.ToLower(os)) + `"/></svg>`)
}
