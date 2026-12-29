package auth

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"

	"connexia/syncserver/internal/config"
	"connexia/syncserver/internal/model"
	"connexia/syncserver/internal/state"
	"connexia/syncserver/internal/store"
)

func setup(t *testing.T) (userID string, account *model.User) {
	t.Helper()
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
	verified := true
	account = &model.User{
		Email: "a@example.com", EmailVerified: &verified, Sessions: map[string]string{},
	}
	state.St.Mu.Lock()
	state.St.Users = map[string]*model.User{"u1": account}
	state.St.Mu.Unlock()
	return "u1", account
}

func post(body string) *http.Request {
	return httptest.NewRequest(http.MethodPost, "/", strings.NewReader(body))
}

// Signing in changes the session map while other requests of the same account
// save or read it. Without a lock the Go runtime aborts the whole process with
// "concurrent map iteration and map write", even without -race.
func TestAccountHandlersAreSafeDuringLogin(t *testing.T) {
	userID, account := setup(t)

	var wg sync.WaitGroup
	run := func(f func()) {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for i := 0; i < 150; i++ {
				f()
			}
		}()
	}
	run(func() {
		state.St.Mu.Lock()
		defer state.St.Mu.Unlock()
		for i := 0; i < 20; i++ {
			state.IssueSession(account)
		}
	})
	for i := 0; i < 3; i++ {
		run(func() { HandleEnable2FA(httptest.NewRecorder(), userID) })
		run(func() { HandleConfirm2FA(httptest.NewRecorder(), post(`{"code":"000000"}`), userID) })
		run(func() { HandleDisable2FA(httptest.NewRecorder(), post(`{"code":"000000"}`), userID) })
		run(func() {
			state.AuthToken("unknown")
			info, _ := state.UserInfoOf(userID)
			HandleAccount(httptest.NewRecorder(), info, userID)
		})
	}
	wg.Wait()
}

func TestAccountHandlersRejectDeletedAccount(t *testing.T) {
	setup(t)
	w := httptest.NewRecorder()
	HandleEnable2FA(w, "gone")
	if w.Code != 401 {
		t.Fatalf("got status %d, want 401", w.Code)
	}
}

func TestHandleAccountReportsState(t *testing.T) {
	userID, _ := setup(t)
	info, ok := state.UserInfoOf(userID)
	if !ok {
		t.Fatal("account not found")
	}
	w := httptest.NewRecorder()
	HandleAccount(w, info, userID)
	var body map[string]any
	if err := json.Unmarshal(w.Body.Bytes(), &body); err != nil {
		t.Fatal(err)
	}
	if body["userId"] != userID || body["emailVerified"] != true || body["totpEnabled"] != false {
		t.Fatalf("unexpected account: %v", body)
	}
}
