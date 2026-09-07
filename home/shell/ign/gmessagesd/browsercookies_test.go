package main

import (
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"testing"
)

func TestDefaultProfilePathPrefersTheInstalledProfile(t *testing.T) {
	// Zen's own profiles.ini shape: the profile it runs is named by the
	// install section, and a stale Default=1 sits on another one.
	const contents = `[Profile1]
Name=Default Profile
IsRelative=1
Path=d50coyjz.Default Profile
Default=1

[Profile0]
Name=Default (release)
IsRelative=1
Path=hkflg5gn.Default (release)

[General]
StartWithLastProfile=1

[Install15B76BAA26BA15E7]
Default=hkflg5gn.Default (release)
Locked=1
`
	got, err := defaultProfilePath(contents)
	if err != nil {
		t.Fatalf("defaultProfilePath: %v", err)
	}
	if got != "hkflg5gn.Default (release)" {
		t.Errorf("got %q", got)
	}
}

func TestDefaultProfilePathFallsBackToTheMarkedProfile(t *testing.T) {
	const contents = `[Profile0]
Path=first.default
IsRelative=1

[Profile1]
Path=second.default
Default=1
`
	got, err := defaultProfilePath(contents)
	if err != nil {
		t.Fatalf("defaultProfilePath: %v", err)
	}
	if got != "second.default" {
		t.Errorf("got %q, want the profile marked Default=1", got)
	}
}

func TestDefaultProfilePathFallsBackToTheOnlyProfile(t *testing.T) {
	got, err := defaultProfilePath("[Profile0]\nPath=only.default\n")
	if err != nil {
		t.Fatalf("defaultProfilePath: %v", err)
	}
	if got != "only.default" {
		t.Errorf("got %q", got)
	}
}

func TestDefaultProfilePathWithoutAProfile(t *testing.T) {
	if _, err := defaultProfilePath("[General]\nVersion=2\n"); err == nil {
		t.Error("expected an error when no profile is named")
	}
}

func TestPickCookiesPrefersTheMessagesHost(t *testing.T) {
	// OSID is set per service, so the Messages one is the only useful copy.
	const rows = `[
		{"host":".docs.google.com","name":"OSID","value":"docs"},
		{"host":"messages.google.com","name":"OSID","value":"messages"},
		{"host":".google.com","name":"SID","value":"sid"}
	]`
	cookies, err := pickCookies([]byte(rows))
	if err != nil {
		t.Fatalf("pickCookies: %v", err)
	}
	if cookies["OSID"] != "messages" {
		t.Errorf("OSID: got %q, want the messages.google.com one", cookies["OSID"])
	}
	if cookies["SID"] != "sid" {
		t.Errorf("SID: got %q", cookies["SID"])
	}
}

func TestPickCookiesSkipsOtherProductHosts(t *testing.T) {
	const rows = `[{"host":"mail.google.com","name":"COMPOSE_SESSION","value":"x"}]`
	cookies, err := pickCookies([]byte(rows))
	if err != nil {
		t.Fatalf("pickCookies: %v", err)
	}
	if len(cookies) != 0 {
		t.Errorf("got %v, want nothing from an unrelated host", cookies)
	}
}

func TestPickCookiesOfNothing(t *testing.T) {
	cookies, err := pickCookies([]byte("  \n"))
	if err != nil {
		t.Fatalf("pickCookies: %v", err)
	}
	if len(cookies) != 0 {
		t.Errorf("got %v", cookies)
	}
}

func TestReadCookieDatabaseReadsAnOpenableCopy(t *testing.T) {
	if _, err := exec.LookPath("sqlite3"); err != nil {
		t.Skip("sqlite3 is not installed")
	}
	dir := t.TempDir()
	database := filepath.Join(dir, "cookies.sqlite")
	build := exec.Command("sqlite3", database,
		`CREATE TABLE moz_cookies (host TEXT, name TEXT, value TEXT);`+
			`INSERT INTO moz_cookies VALUES ('.google.com','SID','the-sid'),`+
			`('messages.google.com','OSID','the-osid'),`+
			`('.example.com','SID','not-google');`)
	if output, err := build.CombinedOutput(); err != nil {
		t.Fatalf("build the test database: %v: %s", err, output)
	}

	cookies, err := readCookieDatabase(database)
	if err != nil {
		t.Fatalf("readCookieDatabase: %v", err)
	}
	if cookies["SID"] != "the-sid" || cookies["OSID"] != "the-osid" {
		t.Errorf("got %v", cookies)
	}
	if len(cookies) != 2 {
		t.Errorf("got %d cookies, want only the google.com ones", len(cookies))
	}
}

func TestCookieDatabasesHonoursTheOverride(t *testing.T) {
	t.Setenv("GMESSAGESD_COOKIE_DB", "/tmp/somewhere/cookies.sqlite")
	databases, err := cookieDatabases()
	if err != nil {
		t.Fatalf("cookieDatabases: %v", err)
	}
	if len(databases) != 1 || databases[0] != "/tmp/somewhere/cookies.sqlite" {
		t.Errorf("got %v", databases)
	}
}

func TestCopyDatabaseTakesTheWriteAheadLog(t *testing.T) {
	dir := t.TempDir()
	original := filepath.Join(dir, "cookies.sqlite")
	if err := os.WriteFile(original, []byte("main"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(original+"-wal", []byte("log"), 0o600); err != nil {
		t.Fatal(err)
	}

	copied, cleanup, err := copyDatabase(original)
	if err != nil {
		t.Fatalf("copyDatabase: %v", err)
	}
	defer cleanup()
	for name, want := range map[string]string{copied: "main", copied + "-wal": "log"} {
		got, err := os.ReadFile(name)
		if err != nil {
			t.Fatalf("read %s: %v", name, err)
		}
		if string(got) != want {
			t.Errorf("%s: got %q, want %q", name, got, want)
		}
	}
}

func TestLooksLikeRejectedSession(t *testing.T) {
	rejected := []error{
		errors.New(`HTTP 401: 16: Request had invalid authentication credentials`),
		errors.New(`resp_body="[,[16,\"SESSION_COOKIE_INVALID\"]]"`),
	}
	for _, err := range rejected {
		if !looksLikeRejectedSession(err) {
			t.Errorf("expected %v to be a rejected session", err)
		}
	}
	for _, err := range []error{nil, errors.New("dial tcp: i/o timeout"), errors.New("HTTP 500")} {
		if looksLikeRejectedSession(err) {
			t.Errorf("did not expect %v to be a rejected session", err)
		}
	}
}
