package teams

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"connexia/syncserver/internal/config"
	"connexia/syncserver/internal/model"
	"connexia/syncserver/internal/state"
	"connexia/syncserver/internal/store"
)

func call(t *testing.T, method, path, userID, body string) (int, map[string]any) {
	t.Helper()
	info, ok := state.UserInfoOf(userID)
	if !ok {
		t.Fatalf("no such user: %s", userID)
	}
	w := httptest.NewRecorder()
	HandleRequest(w, httptest.NewRequest(method, path, strings.NewReader(body)), info, userID)
	var out map[string]any
	if err := json.Unmarshal(w.Body.Bytes(), &out); err != nil {
		t.Fatalf("%s %s: %v", method, path, err)
	}
	return w.Code, out
}

// A second device can only read workspaces if it gets the account's own private
// key back, and nobody else may see it.
func TestUserKeyIsReturnedToItsOwnerOnly(t *testing.T) {
	previous := config.DataDir
	config.DataDir = t.TempDir()
	db, err := store.Open()
	if err != nil {
		t.Fatal(err)
	}
	store.DB = db
	t.Cleanup(func() {
		db.Close()
		config.DataDir = previous
	})
	state.St.Users = map[string]*model.User{
		"u1": {Email: "a@example.com"},
		"u2": {Email: "b@example.com"},
	}

	if code, _ := call(t, http.MethodPost, "/api/me/key", "u1", `{"publicKey":"pub","wrappedPrivateKey":"secret"}`); code != 200 {
		t.Fatalf("saving the key failed: %d", code)
	}
	if _, body := call(t, http.MethodGet, "/api/me/key", "u1", ""); body["wrappedPrivateKey"] != "secret" || body["publicKey"] != "pub" {
		t.Fatalf("unexpected key: %v", body)
	}
	if _, body := call(t, http.MethodGet, "/api/me/key", "u2", ""); body["hasKey"] != false {
		t.Fatalf("another account got a key: %v", body)
	}

	_, ws := call(t, http.MethodPost, "/api/workspaces", "u1", `{"name":"ops","wrappedKey":"w1"}`)
	id := ws["id"].(string)
	call(t, http.MethodPost, "/api/me/key", "u2", `{"publicKey":"pub2","wrappedPrivateKey":"secret2"}`)
	if code, _ := call(t, http.MethodPut, "/api/workspaces/"+id+"/members/u2", "u1", `{"role":"member","wrappedKey":"w2"}`); code != 200 {
		t.Fatalf("adding the member failed: %d", code)
	}
	_, detail := call(t, http.MethodGet, "/api/workspaces/"+id, "u2", "")
	raw, _ := json.Marshal(detail)
	if strings.Contains(string(raw), "secret") || strings.Contains(string(raw), `"w1"`) {
		t.Fatalf("workspace details leak another member's keys: %s", raw)
	}
}
