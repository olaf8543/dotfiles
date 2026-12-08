package main

import (
	"bytes"
	"context"
	"fmt"
	"os"
	"os/exec"
	"time"

	"github.com/rs/zerolog"

	"go.mau.fi/mautrix-gmessages/pkg/libgm"
	"go.mau.fi/mautrix-gmessages/pkg/libgm/events"
)

// qrRefreshInterval is how often Google's pairing key is replaced. The printed
// code goes stale on its own, so a new one takes its place before it does.
const qrRefreshInterval = 30 * time.Second

// qrPairTimeout is how long the phone has to scan before the attempt is
// abandoned.
const qrPairTimeout = 5 * time.Minute

// runQRLogin pairs by scanning a code with the phone, the way
// messages.google.com/web does.
//
// It needs no Google cookies and no account, so it is the way in when
// account-linked pairing reports no registered devices. The session it
// produces is the phone's rather than the account's, and Google expires those
// after about two weeks.
func runQRLogin(log zerolog.Logger) error {
	auth := libgm.NewAuthData()
	client := newClient(auth, log.With().Str("component", "libgm").Logger())
	defer client.Disconnect()

	paired := make(chan error, 1)
	client.SetEventHandler(func(evt any) {
		switch typed := evt.(type) {
		case *events.PairSuccessful:
			paired <- nil
		case *events.ListenFatalError:
			paired <- fmt.Errorf("listen failed while pairing: %w", typed.Error)
		default:
			log.Debug().Type("event_type", evt).Msg("Pairing event")
		}
	})

	code, err := client.StartLogin(log.WithContext(context.Background()))
	if err != nil {
		return fmt.Errorf("start QR pairing: %w", err)
	}
	printPairingCode(code)

	if err = waitForScan(client, paired); err != nil {
		return err
	}
	if err = saveSession(auth); err != nil {
		return err
	}
	path, _ := sessionPath()
	fmt.Fprintf(os.Stderr, "Paired. Session saved to %s\n", path)
	return nil
}

// waitForScan reprints a fresh code until the phone scans one, the attempt
// times out, or listening fails.
func waitForScan(client *libgm.Client, paired <-chan error) error {
	ctx, cancel := context.WithTimeout(context.Background(), qrPairTimeout)
	defer cancel()
	refresh := time.NewTicker(qrRefreshInterval)
	defer refresh.Stop()

	for {
		select {
		case err := <-paired:
			return err
		case <-ctx.Done():
			return fmt.Errorf("no phone scanned the code within %s", qrPairTimeout)
		case <-refresh.C:
			code, err := client.RefreshPhoneRelay()
			if err != nil {
				return fmt.Errorf("refresh pairing code: %w", err)
			}
			printPairingCode(code)
		}
	}
}

// printPairingCode draws the code as a scannable block, falling back to the
// bare URL on a machine without qrencode.
func printPairingCode(code string) {
	fmt.Fprintln(os.Stderr)
	rendered, err := renderQRCode(code)
	if err != nil {
		fmt.Fprintf(os.Stderr, "Could not draw the code (%v). Encode this URL yourself:\n\n%s\n\n", err, code)
		return
	}
	fmt.Fprint(os.Stderr, rendered)
	fmt.Fprintln(os.Stderr, "\nGoogle Messages on your phone: menu > Device pairing > QR code scanner")
}

func renderQRCode(code string) (string, error) {
	var drawn bytes.Buffer
	// Unicode half blocks keep the code inside a normal terminal window; the
	// larger ANSI output does not fit at a readable font size.
	qrencode := exec.Command("qrencode", "-t", "UTF8", "-o", "-", code)
	qrencode.Stdout = &drawn
	if err := qrencode.Run(); err != nil {
		return "", err
	}
	return drawn.String(), nil
}
