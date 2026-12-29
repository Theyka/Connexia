package admin

import (
	"encoding/json"
	"net/http/httptest"
	"testing"

	"connexia/syncserver/internal/model"
	"connexia/syncserver/internal/state"
)

func TestUsersReportsLastSyncAndCaller(t *testing.T) {
	blob, synced := "AAAA", "2026-01-02T03:04:05Z"
	admin := &model.User{Email: "admin@example.com", CreatedAt: "2026-01-01T00:00:00Z", IsAdmin: true, Sessions: map[string]string{}}
	member := &model.User{Email: "member@example.com", CreatedAt: "2026-01-02T00:00:00Z", Sessions: map[string]string{}}
	oldUsers, oldBlobs, oldTeams := state.St.Users, state.St.Blobs, state.St.Teams
	defer func() { state.St.Users, state.St.Blobs, state.St.Teams = oldUsers, oldBlobs, oldTeams }()
	state.St.Users = map[string]*model.User{"a": admin, "m": member}
	state.St.Blobs = map[string]*model.Blob{"a": {Revision: 1, Blob: &blob, UpdatedAt: &synced}, "m": {}}
	state.St.Teams = map[string]*model.Team{"t": {}}

	call := func(token string) *httptest.ResponseRecorder {
		r := httptest.NewRequest("GET", "/api/admin/users", nil)
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		HandleUsers(w, r)
		return w
	}

	w := call(state.IssueSession(admin))
	var got struct {
		Me         string
		Workspaces int
		Users      []struct{ ID, LastSync string }
	}
	if err := json.Unmarshal(w.Body.Bytes(), &got); err != nil || w.Code != 200 {
		t.Fatalf("status %d, %v", w.Code, err)
	}
	if got.Me != "a" || got.Workspaces != 1 || len(got.Users) != 2 {
		t.Fatalf("unexpected reply: %+v", got)
	}
	if got.Users[0].LastSync != synced || got.Users[1].LastSync != "" {
		t.Fatalf("unexpected last syncs: %+v", got.Users)
	}
	if code := call(state.IssueSession(member)).Code; code != 401 {
		t.Fatalf("a member got status %d", code)
	}
}
