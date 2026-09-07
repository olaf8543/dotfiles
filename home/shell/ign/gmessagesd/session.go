package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"

	"go.mau.fi/mautrix-gmessages/pkg/libgm"
)

// errNoSession means the daemon has never been paired on this machine.
var errNoSession = errors.New("no saved session; run `gmessagesd login` first")

// loadSession reads the paired session from disk.
func loadSession() (*libgm.AuthData, error) {
	path, err := sessionPath()
	if err != nil {
		return nil, err
	}
	raw, err := os.ReadFile(path)
	if errors.Is(err, os.ErrNotExist) {
		return nil, errNoSession
	} else if err != nil {
		return nil, fmt.Errorf("read session: %w", err)
	}
	auth := libgm.NewAuthData()
	if err = json.Unmarshal(raw, auth); err != nil {
		return nil, fmt.Errorf("parse session: %w", err)
	}
	return auth, nil
}

// saveSession persists the session atomically, so a crash mid-write cannot
// leave a truncated file that would force a re-pair.
//
// libgm mutates Cookies from HTTP responses on its own goroutines, so the read
// side of the cookie lock is held for the whole marshal.
func saveSession(auth *libgm.AuthData) error {
	path, err := sessionPath()
	if err != nil {
		return err
	}
	auth.CookiesLock.RLock()
	raw, err := json.Marshal(auth)
	auth.CookiesLock.RUnlock()
	if err != nil {
		return fmt.Errorf("serialise session: %w", err)
	}
	temp, err := os.CreateTemp(filepath.Dir(path), ".session-*.json")
	if err != nil {
		return fmt.Errorf("create temp session: %w", err)
	}
	defer os.Remove(temp.Name())
	if err = temp.Chmod(0o600); err != nil {
		return fmt.Errorf("chmod temp session: %w", err)
	}
	if _, err = temp.Write(raw); err != nil {
		return fmt.Errorf("write temp session: %w", err)
	}
	if err = temp.Close(); err != nil {
		return fmt.Errorf("close temp session: %w", err)
	}
	if err = os.Rename(temp.Name(), path); err != nil {
		return fmt.Errorf("install session: %w", err)
	}
	return nil
}
