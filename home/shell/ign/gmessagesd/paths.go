package main

import (
	"fmt"
	"os"
	"path/filepath"
)

const appName = "gmessagesd"

// stateDir holds data that must survive a reboot, i.e. the paired session.
// Example: "/home/oh/.local/state/gmessagesd".
func stateDir() (string, error) {
	base := os.Getenv("XDG_STATE_HOME")
	if base == "" {
		home, err := os.UserHomeDir()
		if err != nil {
			return "", fmt.Errorf("resolve home directory: %w", err)
		}
		base = filepath.Join(home, ".local", "state")
	}
	dir := filepath.Join(base, appName)
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return "", fmt.Errorf("create state directory: %w", err)
	}
	return dir, nil
}

// sessionPath is the JSON-serialised libgm.AuthData for the paired device.
func sessionPath() (string, error) {
	dir, err := stateDir()
	if err != nil {
		return "", err
	}
	return filepath.Join(dir, "session.json"), nil
}

// socketPath is the unix socket the QML front end connects to. It lives in the
// runtime directory so a reboot cannot leave a stale socket behind.
func socketPath() string {
	if override := os.Getenv("GMESSAGESD_SOCKET"); override != "" {
		return override
	}
	runtime := os.Getenv("XDG_RUNTIME_DIR")
	if runtime == "" {
		runtime = os.TempDir()
	}
	return filepath.Join(runtime, appName+".sock")
}

// avatarDir holds cached contact photos. It is a cache rather than state: a
// deleted file costs one thumbnail request.
// Example: "/home/oh/.cache/gmessagesd/avatars".
func avatarDir() (string, error) {
	return cacheDir("avatars")
}

// cacheDir is one of the daemon's cache directories, created if it is not
// there. Example: cacheDir("media") == "/home/oh/.cache/gmessagesd/media".
func cacheDir(name string) (string, error) {
	base := os.Getenv("XDG_CACHE_HOME")
	if base == "" {
		home, err := os.UserHomeDir()
		if err != nil {
			return "", fmt.Errorf("resolve home directory: %w", err)
		}
		base = filepath.Join(home, ".cache")
	}
	dir := filepath.Join(base, appName, name)
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return "", fmt.Errorf("create %s cache directory: %w", name, err)
	}
	return dir, nil
}

// dataDir holds data a person put there, i.e. the vCard export.
// Example: "/home/oh/.local/share/gmessagesd".
func dataDir() (string, error) {
	base := os.Getenv("XDG_DATA_HOME")
	if base == "" {
		home, err := os.UserHomeDir()
		if err != nil {
			return "", fmt.Errorf("resolve home directory: %w", err)
		}
		base = filepath.Join(home, ".local", "share")
	}
	dir := filepath.Join(base, appName)
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return "", fmt.Errorf("create data directory: %w", err)
	}
	return dir, nil
}

// contactsVCardPath is the vCard export the panel takes contact photos from
// when Google's relay has none. Absent by design: a person exports their
// contacts and drops the file here.
// Example: "/home/oh/.local/share/gmessagesd/contacts.vcf".
func contactsVCardPath() string {
	if override := os.Getenv("GMESSAGESD_VCARD"); override != "" {
		return override
	}
	dir, err := dataDir()
	if err != nil {
		return ""
	}
	return filepath.Join(dir, "contacts.vcf")
}

// mediaDir holds downloaded attachments. A cache rather than state: a deleted
// file costs one download.
// Example: "/home/oh/.cache/gmessagesd/media".
func mediaDir() (string, error) {
	return cacheDir("media")
}
