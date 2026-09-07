package main

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"time"
)

// Google session cookies read out of a Firefox-family browser profile.
//
// The Google account session is a set of cookies the browser holds and rotates,
// so the browser is where they should come from: pairing does not have to ask
// for a cURL command out of devtools, and a daemon whose cookies Google has
// rejected can pick up the rotated set on its own.
//
// The read goes through the `sqlite3` command against a copy of the file. The
// browser keeps the original open, and Go's standard library has no sqlite.

// cookieReadTimeout bounds the sqlite3 call, so a wedged copy cannot hold up a
// login or a reconnect.
const cookieReadTimeout = 15 * time.Second

// cookieHostPreference is the order hosts are trusted for a cookie of a given
// name, best first. OSID is set per service and only the messages.google.com
// one is any use; the rest are set on the domain. A cookie on any other host is
// some other Google product's and is left alone.
var cookieHostPreference = []string{"messages.google.com", ".google.com", "google.com"}

// cookieRow is one row of a Firefox-family `moz_cookies` table.
type cookieRow struct {
	Host  string `json:"host"`
	Name  string `json:"name"`
	Value string `json:"value"`
}

// browserCookies is the Google cookie set the browser is holding, and the
// cookies.sqlite it was read from.
func browserCookies() (map[string]string, string, error) {
	databases, err := cookieDatabases()
	if err != nil {
		return nil, "", err
	}
	var failures []string
	for _, database := range databases {
		cookies, err := readCookieDatabase(database)
		if err != nil {
			failures = append(failures, fmt.Sprintf("%s: %v", database, err))
			continue
		}
		if len(cookies) == 0 {
			failures = append(failures, fmt.Sprintf("%s: no google.com cookies", database))
			continue
		}
		return cookies, database, nil
	}
	return nil, "", fmt.Errorf("no browser cookies: %s", strings.Join(failures, "; "))
}

// cookieDatabases are the cookie stores to try, best first.
// GMESSAGESD_COOKIE_DB names one outright, for a browser this does not know
// about or a profile that is not the default one.
func cookieDatabases() ([]string, error) {
	if override := os.Getenv("GMESSAGESD_COOKIE_DB"); override != "" {
		return []string{override}, nil
	}
	var databases []string
	for _, root := range browserProfileRoots() {
		profile, err := defaultProfileDir(root)
		if err != nil {
			continue
		}
		database := filepath.Join(profile, "cookies.sqlite")
		if _, err := os.Stat(database); err == nil {
			databases = append(databases, database)
		}
	}
	if len(databases) == 0 {
		return nil, fmt.Errorf("found no Firefox-family browser profile; set GMESSAGESD_COOKIE_DB to a cookies.sqlite, or pass --paste")
	}
	return databases, nil
}

// browserProfileRoots are the directories a Firefox-family browser keeps its
// profiles.ini in. They all share the format, so a new fork usually only needs
// its directory added here.
func browserProfileRoots() []string {
	home, err := os.UserHomeDir()
	if err != nil {
		return nil
	}
	return []string{
		filepath.Join(home, ".config", "zen"),
		filepath.Join(home, ".var", "app", "app.zen_browser.zen", ".zen"),
		filepath.Join(home, ".mozilla", "firefox"),
		filepath.Join(home, ".var", "app", "org.mozilla.firefox", ".mozilla", "firefox"),
		filepath.Join(home, ".librewolf"),
		filepath.Join(home, ".waterfox"),
	}
}

// defaultProfileDir is the profile directory the browser is actually using.
func defaultProfileDir(root string) (string, error) {
	raw, err := os.ReadFile(filepath.Join(root, "profiles.ini"))
	if err != nil {
		return "", err
	}
	relative, err := defaultProfilePath(string(raw))
	if err != nil {
		return "", fmt.Errorf("%s: %w", root, err)
	}
	if filepath.IsAbs(relative) {
		return relative, nil
	}
	return filepath.Join(root, relative), nil
}

// defaultProfilePath reads the chosen profile out of a profiles.ini.
//
// An [InstallX] section names the profile the browser is actually running, and
// it wins: a fork that has migrated profiles can leave `Default=1` on a profile
// it no longer opens. Without one, `Default=1` decides, and failing that the
// only profile there is.
func defaultProfilePath(contents string) (string, error) {
	sections := parseINI(contents)
	for _, section := range sections {
		if strings.HasPrefix(section.name, "Install") && section.keys["Default"] != "" {
			return section.keys["Default"], nil
		}
	}
	var firstProfile string
	for _, section := range sections {
		path := section.keys["Path"]
		if !strings.HasPrefix(section.name, "Profile") || path == "" {
			continue
		}
		if section.keys["Default"] == "1" {
			return path, nil
		}
		if firstProfile == "" {
			firstProfile = path
		}
	}
	if firstProfile != "" {
		return firstProfile, nil
	}
	return "", fmt.Errorf("profiles.ini names no profile")
}

// iniSection is one [Name] block of an ini file, in file order.
type iniSection struct {
	name string
	keys map[string]string
}

func parseINI(contents string) []iniSection {
	var sections []iniSection
	for _, line := range strings.Split(contents, "\n") {
		line = strings.TrimSpace(line)
		if strings.HasPrefix(line, "[") && strings.HasSuffix(line, "]") {
			sections = append(sections, iniSection{
				name: strings.Trim(line, "[]"),
				keys: make(map[string]string),
			})
			continue
		}
		key, value, found := strings.Cut(line, "=")
		if !found || len(sections) == 0 {
			continue
		}
		sections[len(sections)-1].keys[strings.TrimSpace(key)] = strings.TrimSpace(value)
	}
	return sections
}

// readCookieDatabase returns the Google cookies in one cookies.sqlite.
func readCookieDatabase(path string) (map[string]string, error) {
	copied, cleanup, err := copyDatabase(path)
	if err != nil {
		return nil, err
	}
	defer cleanup()

	ctx, cancel := context.WithTimeout(context.Background(), cookieReadTimeout)
	defer cancel()

	const query = `SELECT host, name, value FROM moz_cookies WHERE host LIKE '%google.com'`
	output, err := exec.CommandContext(ctx, "sqlite3", "-json", copied, query).Output()
	if err != nil {
		return nil, fmt.Errorf("read cookies with sqlite3 (is it installed?): %w", err)
	}
	return pickCookies(output)
}

// copyDatabase copies a cookie store somewhere writable, because the browser
// holds the original open and sqlite needs to replay its write-ahead log to see
// the newest cookies.
func copyDatabase(path string) (string, func(), error) {
	dir, err := os.MkdirTemp("", "gmessagesd-cookies-*")
	if err != nil {
		return "", nil, fmt.Errorf("create temporary directory: %w", err)
	}
	cleanup := func() { os.RemoveAll(dir) }
	copied := filepath.Join(dir, "cookies.sqlite")
	if err = copyFile(path, copied); err != nil {
		cleanup()
		return "", nil, err
	}
	// The log and shared-memory files are absent on a cleanly closed database.
	for _, suffix := range []string{"-wal", "-shm"} {
		_ = copyFile(path+suffix, copied+suffix)
	}
	return copied, cleanup, nil
}

func copyFile(from, to string) error {
	source, err := os.Open(from)
	if err != nil {
		return err
	}
	defer source.Close()
	destination, err := os.OpenFile(to, os.O_WRONLY|os.O_CREATE|os.O_TRUNC, 0o600)
	if err != nil {
		return err
	}
	defer destination.Close()
	if _, err = io.Copy(destination, source); err != nil {
		return err
	}
	return destination.Close()
}

// pickCookies reduces the rows to one value per cookie name, taking the
// best-ranked host each name appears on.
func pickCookies(sqliteJSON []byte) (map[string]string, error) {
	if len(strings.TrimSpace(string(sqliteJSON))) == 0 {
		return nil, nil
	}
	var rows []cookieRow
	if err := json.Unmarshal(sqliteJSON, &rows); err != nil {
		return nil, fmt.Errorf("parse sqlite3 output: %w", err)
	}
	cookies := make(map[string]string)
	chosenRank := make(map[string]int)
	for _, row := range rows {
		rank := hostRank(row.Host)
		if rank == len(cookieHostPreference) {
			continue
		}
		if existing, taken := chosenRank[row.Name]; taken && existing <= rank {
			continue
		}
		cookies[row.Name] = row.Value
		chosenRank[row.Name] = rank
	}
	return cookies, nil
}

// hostRank is how much a host is trusted for a cookie, lowest first. An
// unlisted host ranks past the end of the list.
func hostRank(host string) int {
	if index := slices.Index(cookieHostPreference, host); index >= 0 {
		return index
	}
	return len(cookieHostPreference)
}
