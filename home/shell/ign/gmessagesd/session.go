package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"time"

	"github.com/rs/zerolog"
	"go.mau.fi/mautrix-gmessages/pkg/libgm"
	"go.mau.fi/util/exhttp"
)

// errNoSession means the daemon has never been paired on this machine.
var errNoSession = errors.New("no saved session; run `gmessagesd login` first")

// httpSettings are the timeouts every libgm client is built with: libgm's own
// from before it took them from its caller, so a request that hangs gives up
// on the schedule it always has. The long poll gets its own longer limit
// inside libgm.
var httpSettings = exhttp.ClientSettings{
	TLSHandshakeTimeout:   10 * time.Second,
	ResponseHeaderTimeout: 20 * time.Second,
	GlobalTimeout:         2 * time.Minute,
}.WithDialTimeout(10 * time.Second)

// newClient is a libgm client for one session, with no push keys: the daemon
// holds a long poll open instead of receiving web push.
func newClient(auth *libgm.AuthData, log zerolog.Logger) *libgm.Client {
	return libgm.NewClient(auth, nil, log, httpSettings)
}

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
// libgm mutates Cookies from HTTP responses on its own goroutines. AuthData's
// own MarshalJSON holds the read side of the cookie lock for the marshal, so
// taking it here too would read-lock it twice, which deadlocks when a writer
// queues between the two.
func saveSession(auth *libgm.AuthData) error {
	path, err := sessionPath()
	if err != nil {
		return err
	}
	raw, err := json.Marshal(auth)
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
