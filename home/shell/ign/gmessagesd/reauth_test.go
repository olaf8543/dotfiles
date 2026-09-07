package main

import (
	"errors"
	"fmt"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/rs/zerolog"

	"go.mau.fi/mautrix-gmessages/pkg/libgm"
)

func newCookieBridge(t *testing.T, cookies map[string]string) *Bridge {
	t.Helper()
	auth := libgm.NewAuthData()
	auth.SetCookies(cookies)
	hub := NewHub()
	return &Bridge{auth: auth, log: zerolog.Nop(), hub: hub, statusHolder: newStatusHolder(accountGoogle, hub)}
}

func TestCookiesDifferOnTheRotatingCookie(t *testing.T) {
	held := map[string]string{
		"SID": "a", "HSID": "b", "OSID": "c", "SSID": "d", "APISID": "e", "SAPISID": "f",
		rotatingCookie: "old",
	}
	bridge := newCookieBridge(t, held)

	same := map[string]string{}
	for name, value := range held {
		same[name] = value
	}
	if bridge.cookiesDiffer(same) {
		t.Error("an identical set is not a reason to reconnect")
	}

	rotated := map[string]string{}
	for name, value := range held {
		rotated[name] = value
	}
	rotated[rotatingCookie] = "new"
	if !bridge.cookiesDiffer(rotated) {
		t.Error("a rotated cookie is exactly what a reconnect is for")
	}
}

func TestCookiesDifferOnARequiredCookie(t *testing.T) {
	bridge := newCookieBridge(t, map[string]string{"SID": "a"})
	if !bridge.cookiesDiffer(map[string]string{"SID": "b"}) {
		t.Error("expected a changed SID to count")
	}
}

func TestRecentFailureStandsForTheSameRejection(t *testing.T) {
	bridge := newCookieBridge(t, nil)
	if _, recent := bridge.recentFailure(); recent {
		t.Error("a bridge that has never healed has no outcome to stand by")
	}

	failure := errors.New("the browser has no Google session")
	bridge.lastHeal = time.Now()
	bridge.lastHealErr = failure
	outcome, recent := bridge.recentFailure()
	if !recent || !errors.Is(outcome, failure) {
		t.Errorf("got (%v, %v), want the last attempt's failure", outcome, recent)
	}

	bridge.lastHeal = time.Now().Add(-reauthWindow - time.Second)
	if _, recent = bridge.recentFailure(); recent {
		t.Error("an old attempt must not answer a fresh rejection")
	}
}

// A heal that worked says nothing about the next rejection: the session it
// built is the one that has now been rejected, so the browser is worth another
// look rather than a cached "it worked last time".
func TestRecentFailureIgnoresASuccessfulHeal(t *testing.T) {
	bridge := newCookieBridge(t, nil)
	bridge.lastHeal = time.Now()
	bridge.lastHealErr = nil
	if _, recent := bridge.recentFailure(); recent {
		t.Error("a successful heal must not answer a later rejection")
	}
}

// One rotation is rejected from several directions at once -- the long poll,
// and whatever read was in flight. The first of them replaces the session; the
// rest must use it rather than each replacing it again.
func TestHealSessionSkipsAReplacedSession(t *testing.T) {
	bridge := newCookieBridge(t, nil)
	bridge.sessionGeneration.Store(4)
	if err := bridge.healSession("a stale rejection", 3); err != nil {
		t.Errorf("got %v, want a rejection on an old session to be nothing to do", err)
	}
	if got := bridge.sessionGeneration.Load(); got != 4 {
		t.Errorf("generation is %d, want it untouched at 4", got)
	}
}

func TestIsSameGoogleAccountIgnoresTheRotatingCookie(t *testing.T) {
	held := map[string]string{
		"SID": "a", "HSID": "b", "OSID": "c", "SSID": "d", "APISID": "e", "SAPISID": "f",
		rotatingCookie: "old",
	}
	bridge := newCookieBridge(t, held)

	rotated := map[string]string{}
	for name, value := range held {
		rotated[name] = value
	}
	rotated[rotatingCookie] = "new"
	if !bridge.isSameGoogleAccount(rotated) {
		t.Error("a rotation is the same account, which is the whole point of following it")
	}

	other := map[string]string{}
	for name, value := range held {
		other[name] = value
	}
	other["SID"] = "someone else"
	if bridge.isSameGoogleAccount(other) {
		t.Error("a different SID is a different account and must be left alone")
	}
}

func TestRetryingAfterHealPassesThroughWhatIsNotARejection(t *testing.T) {
	bridge := newCookieBridge(t, nil)
	refused := errors.New("phone offline")
	calls := 0
	_, err := retryingAfterHeal(bridge, "a send was rejected", func() (string, error) {
		calls++
		return "", refused
	})
	if !errors.Is(err, refused) {
		t.Errorf("got %v, want the call's own error", err)
	}
	if calls != 1 {
		t.Errorf("called %d times, want 1: only a rejected session is worth a second try", calls)
	}
}

func TestRetryingAfterHealReturnsASuccessUntouched(t *testing.T) {
	bridge := newCookieBridge(t, nil)
	got, err := retryingAfterHeal(bridge, "a thread read was rejected", func() (string, error) {
		return "ok", nil
	})
	if err != nil || got != "ok" {
		t.Errorf("got (%q, %v), want (\"ok\", nil)", got, err)
	}
}

// A rejection the heal cannot answer keeps both halves of the story: what
// Google said, and what stopped the daemon from fixing it.
func TestRetryingAfterHealReportsWhyItCouldNotHeal(t *testing.T) {
	bridge := newCookieBridge(t, nil)
	bridge.lastHeal = time.Now()
	bridge.lastHealErr = errSameCookies

	rejection := errors.New("HTTP 401: 16: Request had invalid authentication credentials")
	_, err := retryingAfterHeal(bridge, "a thread read was rejected", func() ([]Message, error) {
		return nil, rejection
	})
	if !errors.Is(err, rejection) {
		t.Errorf("got %v, want Google's own rejection kept", err)
	}
	if !strings.Contains(err.Error(), "messages.google.com/web") {
		t.Errorf("got %v, want it to say what the user has to go and do", err)
	}
}

func TestNothingToReturnCarriesTheError(t *testing.T) {
	refused := errors.New("Google refused the reaction")
	_, err := nothingToReturn(func() error { return refused })()
	if !errors.Is(err, refused) {
		t.Errorf("got %v, want the wrapped call's error", err)
	}
}

// writeCookieDatabase builds a cookies.sqlite the way a Firefox-family browser
// holds one, so the follower can be driven end to end.
func writeCookieDatabase(t *testing.T, cookies map[string]string) string {
	t.Helper()
	if _, err := exec.LookPath("sqlite3"); err != nil {
		t.Skip("sqlite3 is not installed")
	}
	database := filepath.Join(t.TempDir(), "cookies.sqlite")
	rows := make([]string, 0, len(cookies))
	for name, value := range cookies {
		rows = append(rows, fmt.Sprintf("('.google.com','%s','%s')", name, value))
	}
	build := exec.Command("sqlite3", database,
		`CREATE TABLE moz_cookies (host TEXT, name TEXT, value TEXT);`+
			`INSERT INTO moz_cookies VALUES `+strings.Join(rows, ",")+`;`)
	if output, err := build.CombinedOutput(); err != nil {
		t.Fatalf("build the test cookie database: %v: %s", err, output)
	}
	return database
}

// fullCookieSet is a complete Google session, with the rotating cookie at the
// given value.
func fullCookieSet(rotation string) map[string]string {
	return map[string]string{
		"SID": "a", "HSID": "b", "OSID": "c", "SSID": "d", "APISID": "e",
		"SAPISID": "f", rotatingCookie: rotation,
	}
}

// The follower is what keeps the session from going stale on Google's
// schedule: a rotation is taken before Google ever rejects it.
func TestFollowerTakesTheBrowsersRotation(t *testing.T) {
	t.Setenv("XDG_STATE_HOME", t.TempDir())
	t.Setenv("GMESSAGESD_COOKIE_DB", writeCookieDatabase(t, fullCookieSet("new")))
	bridge := newCookieBridge(t, fullCookieSet("old"))

	bridge.takeRotatedCookies()

	bridge.auth.CookiesLock.RLock()
	got := bridge.auth.Cookies[rotatingCookie]
	bridge.auth.CookiesLock.RUnlock()
	if got != "new" {
		t.Errorf("holding %q, want the browser's rotated cookie", got)
	}
	if bridge.sessionGeneration.Load() != 1 {
		t.Error("taking a rotation replaces the session, so the generation moves")
	}
}

// A browser signed into a different account must be left alone: adopting it
// would break the pairing, and a background tick does not get to decide that.
func TestFollowerLeavesADifferentAccountAlone(t *testing.T) {
	t.Setenv("XDG_STATE_HOME", t.TempDir())
	someoneElse := fullCookieSet("new")
	someoneElse["SID"] = "a different account"
	t.Setenv("GMESSAGESD_COOKIE_DB", writeCookieDatabase(t, someoneElse))
	bridge := newCookieBridge(t, fullCookieSet("old"))

	bridge.takeRotatedCookies()

	bridge.auth.CookiesLock.RLock()
	got := bridge.auth.Cookies["SID"]
	bridge.auth.CookiesLock.RUnlock()
	if got != "a" {
		t.Errorf("holding %q, want the paired account's own cookie", got)
	}
	if bridge.sessionGeneration.Load() != 0 {
		t.Error("nothing was replaced, so the generation must not move")
	}
}

// An unchanged browser is the ordinary case, and costs nothing but the read.
func TestFollowerDoesNothingWithoutARotation(t *testing.T) {
	t.Setenv("XDG_STATE_HOME", t.TempDir())
	t.Setenv("GMESSAGESD_COOKIE_DB", writeCookieDatabase(t, fullCookieSet("same")))
	bridge := newCookieBridge(t, fullCookieSet("same"))

	bridge.takeRotatedCookies()

	if bridge.sessionGeneration.Load() != 0 {
		t.Error("nothing was replaced, so the generation must not move")
	}
}

// A browser with no Google session in it is not a rotation, and taking it
// would leave the daemon holding cookies that cannot pair.
func TestFollowerRefusesAnIncompleteCookieSet(t *testing.T) {
	t.Setenv("XDG_STATE_HOME", t.TempDir())
	t.Setenv("GMESSAGESD_COOKIE_DB", writeCookieDatabase(t, map[string]string{"SID": "a"}))
	bridge := newCookieBridge(t, fullCookieSet("old"))

	bridge.takeRotatedCookies()

	if bridge.sessionGeneration.Load() != 0 {
		t.Error("an unusable set is not a rotation")
	}
}

// A heal with no browser to take cookies from must report that, not fall over
// on the way to reporting it.
func TestHealSessionReportsAnUnreadableBrowser(t *testing.T) {
	t.Setenv("XDG_STATE_HOME", t.TempDir())
	t.Setenv("GMESSAGESD_COOKIE_DB", filepath.Join(t.TempDir(), "not-there.sqlite"))
	bridge := newCookieBridge(t, fullCookieSet("old"))

	err := bridge.healSession("a thread read was rejected", 0)
	if err == nil {
		t.Fatal("want the reason the browser could not be read")
	}
	if bridge.Status().Error == "" {
		t.Error("want the failure left in the status for the panel to show")
	}
	if bridge.sessionGeneration.Load() != 0 {
		t.Error("nothing was replaced, so the generation must not move")
	}
}
