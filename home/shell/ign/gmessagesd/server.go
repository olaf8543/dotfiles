package main

import (
	"context"
	"errors"
	"fmt"
	"net"
	"os"
	"sync"
	"time"

	"github.com/rs/zerolog"
)

// Server accepts front ends on a unix socket and hands each one to the
// protocol. Use it when the daemon outlives the shell; a shell that owns the
// daemon can run the protocol on stdio instead.
type Server struct {
	protocol *Protocol
	listener net.Listener
}

// Listen claims the socket path. A path that is already answering means
// another daemon owns it, which is an error rather than something to clobber.
func Listen(path string, accounts *accountSet, hub *Hub, log zerolog.Logger) (*Server, error) {
	if err := clearStaleSocket(path); err != nil {
		return nil, err
	}
	listener, err := net.Listen("unix", path)
	if err != nil {
		return nil, fmt.Errorf("listen on %s: %w", path, err)
	}
	if err = os.Chmod(path, 0o600); err != nil {
		_ = listener.Close()
		return nil, fmt.Errorf("restrict socket permissions: %w", err)
	}
	return &Server{protocol: NewProtocol(accounts, hub, log), listener: listener}, nil
}

func clearStaleSocket(path string) error {
	if _, err := os.Stat(path); errors.Is(err, os.ErrNotExist) {
		return nil
	}
	if conn, err := net.DialTimeout("unix", path, time.Second); err == nil {
		_ = conn.Close()
		return fmt.Errorf("another gmessagesd is already listening on %s", path)
	}
	if err := os.Remove(path); err != nil {
		return fmt.Errorf("remove stale socket %s: %w", path, err)
	}
	return nil
}

// Serve accepts connections until ctx is cancelled or the listener closes.
func (s *Server) Serve(ctx context.Context) error {
	var connections sync.WaitGroup
	defer connections.Wait()
	for {
		conn, err := s.listener.Accept()
		if err != nil {
			if ctx.Err() != nil || errors.Is(err, net.ErrClosed) {
				return nil
			}
			return fmt.Errorf("accept: %w", err)
		}
		connections.Add(1)
		// One goroutine per front end, so a slow client cannot block accepts.
		// It ends with the connection or with ctx, both guaranteed before
		// Serve returns.
		go func() {
			defer connections.Done()
			defer conn.Close()
			s.protocol.ServeStream(ctx, conn, conn)
		}()
	}
}

func (s *Server) Close() error {
	return s.listener.Close()
}
