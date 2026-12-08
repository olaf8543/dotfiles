// Command gmessagesd bridges a Google Messages account to a line-oriented JSON
// protocol, so a desktop shell widget can read and send texts without a browser.
//
// Usage:
//
//	gmessagesd accounts which Google account each account index reaches
//	gmessagesd login    pair with a Google account
//	gmessagesd cookies  refresh the saved session's cookies without pairing
//	gmessagesd login-qr pair by scanning a code with the phone (being retired)
//	gmessagesd serve    speak the protocol on stdin/stdout
//	gmessagesd run      speak the protocol on a unix socket
//	gmessagesd dump     print the conversation list as JSON and exit
//	gmessagesd unpair   revoke the pairing and delete the saved session
package main

import (
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"os/signal"
	"strings"
	"syscall"
	"time"

	"github.com/rs/zerolog"

	"go.mau.fi/mautrix-gmessages/pkg/libgm"
)

// sessionSaveInterval bounds how much cookie rotation is lost if the daemon is
// killed without running its shutdown path.
const sessionSaveInterval = 5 * time.Minute

func main() {
	if len(os.Args) < 2 {
		fmt.Fprintln(os.Stderr, usage)
		os.Exit(2)
	}
	command := os.Args[1]
	verbose := os.Getenv("GMESSAGESD_DEBUG") != ""
	log := newLogger(verbose)

	var err error
	switch command {
	case "accounts":
		err = runAccounts(log, os.Args[2:])
	case "login":
		err = runLogin(log, os.Args[2:])
	case "cookies":
		err = runRefreshCookies(log, os.Args[2:])
	case "login-qr":
		err = runQRLogin(log)
	case "serve":
		err = runStdioServe(log)
	case "run":
		err = runDaemon(log)
	case "dump":
		err = runDump(log)
	case "contacts":
		err = runContacts(log, os.Args[2:])
	case "unpair":
		err = runUnpair(log)
	case "-h", "--help", "help":
		fmt.Println(usage)
		return
	default:
		fmt.Fprintf(os.Stderr, "unknown command %q\n\n%s\n", command, usage)
		os.Exit(2)
	}
	if err != nil {
		fmt.Fprintf(os.Stderr, "error: %v\n", err)
		os.Exit(1)
	}
}

const usage = `gmessagesd - Google Messages for a desktop shell

  gmessagesd accounts which Google account each account index reaches, for a
                      browser signed into several
  gmessagesd login    pair with a Google account
                      [--authuser N] to pair an account other than the default
  gmessagesd cookies  refresh the saved session's cookies, keeping the pairing;
                      what to run when Google says the session is invalid
  gmessagesd login-qr pair by scanning a code with the phone; Google is
                      retiring the scanner in the phone app
  gmessagesd serve    speak the protocol on stdin/stdout, for a shell that
                      owns the daemon as a child process
  gmessagesd run      speak the protocol on a unix socket, for a daemon that
                      outlives the shell
  gmessagesd dump     print the conversation list as JSON and exit
  gmessagesd contacts read the vCard export and report the photos it holds
                      [path] to read a file other than the default
  gmessagesd unpair   revoke the pairing and delete the saved session

Cookies come from the browser's own profile. Every command that needs them
takes --paste to type or paste them in instead.

Environment:
  GMESSAGESD_SOCKET   override the socket path
  GMESSAGESD_COOKIE_DB  a cookies.sqlite to read instead of the default profile
  GMESSAGESD_VCARD    a vCard export to take contact photos from, instead of
                      ~/.local/share/gmessagesd/contacts.vcf
  GMESSAGESD_DEBUG    set to anything for debug logging`

// runContacts reads the vCard export and says what the panel will get out of
// it, so a person can see the file was found without waiting on a thread list.
// It reports counts only: the export is a directory of real people.
func runContacts(log zerolog.Logger, args []string) error {
	path := contactsVCardPath()
	if len(args) > 0 {
		path = args[0]
	}
	if path == "" {
		return fmt.Errorf("no vCard export path to read")
	}
	loaded, err := newAvatarStore(log).LoadVCardPhotos(path)
	if err != nil {
		return err
	}
	if loaded == 0 {
		fmt.Printf("No contact photos in %s.\n\nExport your contacts from contacts.google.com and save the .vcf there.\n", path)
		return nil
	}
	cache, err := avatarDir()
	if err != nil {
		return err
	}
	fmt.Printf("%d contact photos read from %s\nCached in %s\n", loaded, path, cache)
	return nil
}

func newLogger(verbose bool) zerolog.Logger {
	level := zerolog.InfoLevel
	if verbose {
		level = zerolog.TraceLevel
	}
	writer := zerolog.NewConsoleWriter(func(w *zerolog.ConsoleWriter) {
		w.Out = os.Stderr
		w.TimeFormat = time.TimeOnly
	})
	return zerolog.New(writer).Level(level).With().Timestamp().Logger()
}

// pairingFlags parses the flags shared by the commands that need cookies.
func pairingFlags(command string, args []string) (authUser int, paste bool, err error) {
	flags := flag.NewFlagSet(command, flag.ContinueOnError)
	index := flags.Int("authuser", 0, "Google account index, as in the /u/N/ prefix of a Messages URL")
	pasted := flags.Bool("paste", false, "paste cookies on stdin instead of reading the browser's own")
	if err = flags.Parse(args); err != nil {
		return 0, false, err
	}
	if *index < 0 {
		return 0, false, fmt.Errorf("--authuser must not be negative")
	}
	return *index, *pasted, nil
}

// gatherCookies takes the Google cookies from the browser, which is where they
// live and where they are rotated, and falls back to a paste when it cannot --
// or when the user asked for one.
func gatherCookies(paste bool) (map[string]string, error) {
	if !paste {
		cookies, source, err := browserCookies()
		if err != nil {
			fmt.Fprintf(os.Stderr, "Could not read the browser's cookies (%v).\n", err)
		} else if missing := missingCookies(cookies); len(missing) > 0 {
			return nil, fmt.Errorf("%s has no Google session (missing %s); sign in at https://myaccount.google.com in that browser, or pass --paste", source, strings.Join(missing, ", "))
		} else {
			fmt.Fprintf(os.Stderr, "Read the Google session from %s\n", source)
			return cookies, nil
		}
	}
	fmt.Fprint(os.Stderr, pasteInstructions)
	return readPastedCookies()
}

// readPastedCookies takes the cookies from stdin and rejects a set that cannot
// pair.
func readPastedCookies() (map[string]string, error) {
	raw, err := io.ReadAll(os.Stdin)
	if err != nil {
		return nil, fmt.Errorf("read cookies from stdin: %w", err)
	}
	cookies, err := parseCookies(string(raw))
	if err != nil {
		return nil, err
	}
	if missing := missingCookies(cookies); len(missing) > 0 {
		return nil, fmt.Errorf("missing required cookies: %s", strings.Join(missing, ", "))
	}
	return cookies, nil
}

// runLogin performs account-linked (Gaia) pairing. The user copies their
// Google cookies out of a browser, then confirms an emoji on the phone.
func runLogin(log zerolog.Logger, args []string) error {
	authUser, paste, err := pairingFlags("login", args)
	if err != nil {
		return err
	}
	cookies, err := gatherCookies(paste)
	if err != nil {
		return err
	}

	auth := libgm.NewAuthData()
	auth.SetCookies(cookies)
	auth.AuthUser = authUser
	client := newClient(auth, log.With().Str("component", "libgm").Logger())
	client.SetEventHandler(func(evt any) {
		log.Debug().Type("event_type", evt).Msg("Pairing event")
	})
	defer client.Disconnect()

	ctx := context.Background()
	if err = client.FetchConfig(ctx); err != nil {
		return fmt.Errorf("fetch config (are the cookies current?): %w", err)
	}
	// Which Google account the cookies actually reached. One cookie set covers
	// every signed-in account, and the index picks between them, so this is
	// the check that the right one is being paired.
	account := client.Config.GetDeviceInfo().GetEmail()
	fmt.Fprintf(os.Stderr, "Signed in as %s (account index %d)\n", account, authUser)

	err = client.DoGaiaPairing(ctx, func(emoji string) {
		fmt.Fprintf(os.Stderr, "\nTap this emoji in Google Messages on your phone:\n\n    %s\n\n", emoji)
	})
	if errors.Is(err, libgm.ErrNoDevicesFound) {
		return fmt.Errorf("%w for %s\n%s", err, account, noDevicesHelp)
	} else if err != nil && strings.Contains(err.Error(), "CLIENT_ATTESTATION") {
		return fmt.Errorf("pair: %w\n%s", err, attestationHelp)
	} else if err != nil {
		return fmt.Errorf("pair: %w", err)
	}
	if err = saveSession(auth); err != nil {
		return err
	}
	path, _ := sessionPath()
	fmt.Fprintf(os.Stderr, "Paired. Session saved to %s\n", path)
	return nil
}

// runRefreshCookies replaces the saved session's cookies, keeping the pairing.
// The pairing does not expire; the cookies do, so this is the answer to a
// session Google has started rejecting, and it needs no emoji on the phone.
func runRefreshCookies(log zerolog.Logger, args []string) error {
	_, paste, err := pairingFlags("cookies", args)
	if err != nil {
		return err
	}
	auth, err := loadSession()
	if err != nil {
		return err
	}
	cookies, err := gatherCookies(paste)
	if err != nil {
		return err
	}
	auth.SetCookies(cookies)

	// Prove the cookies reach the paired account before overwriting the saved
	// session with them.
	client := newClient(auth, log.With().Str("component", "libgm").Logger())
	defer client.Disconnect()
	ctx, cancel := context.WithTimeout(context.Background(), requestTimeout)
	defer cancel()
	if err = client.FetchConfig(ctx); err != nil {
		return fmt.Errorf("the new cookies do not reach Google (is the browser signed in?): %w", err)
	}
	if err = saveSession(auth); err != nil {
		return err
	}
	fmt.Fprintf(os.Stderr, "Cookies refreshed for %s (account index %d).\n%s",
		client.Config.GetDeviceInfo().GetEmail(), auth.AuthUser, refreshedCookiesHelp)
	return nil
}

const refreshedCookiesHelp = `A running daemon holds the session it started with, so press r in the
messages panel to pick this up (or restart the shell).
`

// attestationHelp explains a pairing the phone refused for want of client
// attestation, which libgm cannot provide. Google Messages beta builds from
// late August 2026 on demand it; the stable build did not as of November 2026.
// See https://github.com/mautrix/gmessages/issues/91.
const attestationHelp = `
The phone asked for client attestation, which this client cannot provide.
That comes from a Google Messages beta build. Leave the beta in the Play
Store, install the stable Google Messages, and run login again.`

const noDevicesHelp = `
Google has no phone registered against that account. Either:

  - that is not the account your phone's Google Messages is signed into, or
  - the phone is not set up for device pairing at all.

Run "gmessagesd accounts" with the same cookies to see every account the
browser is signed into and which one has a phone, then pair that index:

    gmessagesd login --authuser N`

const pasteInstructions = `Paste your Google cookies, then press Ctrl-D.

  1. Open https://messages.google.com/web in a browser where you are signed in.
  2. Open devtools, Network tab, reload the page.
  3. Right-click any messages.google.com request, Copy > Copy as cURL.
  4. Paste it here and press Ctrl-D.

A JSON object of cookies, or a bare "Cookie:" header value, also works.
`

// openStore opens the message database, or says why it could not and carries
// on with one in memory. Google is readable from the wire either way; only what
// survives a restart is lost. In memory rather than none, because attachments
// are fetched with keys the store holds.
func openStore(log zerolog.Logger) *Store {
	path, err := storePath()
	if err == nil {
		var store *Store
		if store, err = OpenStore(path); err == nil {
			log.Debug().Str("path", path).Msg("Opened the message store")
			return store
		}
	}
	log.Err(err).Msg("No message store; threads will not survive a restart")
	store, memoryErr := OpenMemoryStore()
	if memoryErr != nil {
		log.Err(memoryErr).Msg("No message store in memory either; attachments will not download")
		return nil
	}
	return store
}

// runStdioServe speaks the protocol on stdin and stdout. Logs stay on stderr,
// so stdout carries nothing but protocol JSON.
func runStdioServe(log zerolog.Logger) error {
	auth, err := loadSession()
	if err != nil {
		return err
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	hub := NewHub()
	store := openStore(log)
	defer store.Close()
	bridge := NewBridge(auth, log, hub, store)
	defer bridge.Stop()

	// Connect while the protocol loop below is already answering from the
	// store. See startingUp.
	connected := make(chan struct{})
	accounts := newAccountSet(startingUp{backend: bridge, connected: connected})
	go func() {
		err := bridge.Connect()
		close(connected)
		// Follow the browser's cookie rotation, which is what keeps the
		// session from going stale on Google's schedule. Started once the
		// connect has ended, as it was when the connect came first; safe
		// because a tick only swaps in a newer set of the same account's
		// cookies, which is idempotent, and it exits with the context.
		go bridge.FollowBrowserCookies(ctx)
		if err != nil {
			log.Err(err).Msg("Failed to connect; serving anyway so the front end can show the error")
			return
		}
		bridge.Seed(ctx)
	}()

	// Persist rotated cookies periodically. It exits with the context, and a
	// missed save only costs a re-login, so errors are logged and dropped.
	go saveSessionPeriodically(ctx, auth, log)

	// Shut down on a signal, which the protocol loop below cannot do for
	// itself: it is blocked reading stdin, and a cancelled context does not
	// unblock a read. Without this a SIGTERM is ignored outright, and the only
	// way to replace a running daemon is SIGKILL -- which loses the rotated
	// cookies it had not saved yet.
	//
	// Concurrent because the loop below owns this goroutine's caller; safe
	// because it runs the same teardown the deferred calls would and then
	// leaves, and nothing after it can observe the difference.
	go stopOnSignal(ctx, log, bridge, store)

	NewProtocol(accounts, hub, log).ServeStream(ctx, os.Stdin, os.Stdout)
	return nil
}

// stopOnSignal tears the daemon down when ctx ends and exits the process.
func stopOnSignal(ctx context.Context, log zerolog.Logger, bridge *Bridge, store *Store) {
	<-ctx.Done()
	log.Info().Msg("Signalled; shutting down")
	bridge.Stop()
	if err := store.Close(); err != nil {
		log.Err(err).Msg("Failed to close the message store")
	}
	os.Exit(0)
}

func runDaemon(log zerolog.Logger) error {
	auth, err := loadSession()
	if err != nil {
		return err
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	hub := NewHub()
	store := openStore(log)
	defer store.Close()
	bridge := NewBridge(auth, log, hub, store)
	defer bridge.Stop()

	if err = bridge.Start(ctx); err != nil {
		log.Err(err).Msg("Failed to connect; serving anyway so the front end can show the error")
	}
	accounts := newAccountSet(bridge)

	server, err := Listen(socketPath(), accounts, hub, log)
	if err != nil {
		return err
	}
	defer server.Close()
	log.Info().Str("socket", socketPath()).Msg("Listening")

	// Persist rotated cookies periodically. It exits with the daemon, and a
	// missed save only costs a re-login, so errors are logged and dropped.
	go saveSessionPeriodically(ctx, auth, log)

	// Follow the browser's cookie rotation, which is what keeps the session
	// from going stale on Google's schedule. Concurrent because Serve below
	// owns the goroutine it is called on; safe because a tick only swaps in a
	// newer set of the same account's cookies, which is idempotent, and it
	// exits with the context.
	go bridge.FollowBrowserCookies(ctx)

	// Unblock Serve's Accept when the signal arrives.
	go func() {
		<-ctx.Done()
		_ = server.Close()
	}()

	return server.Serve(ctx)
}

func saveSessionPeriodically(ctx context.Context, auth *libgm.AuthData, log zerolog.Logger) {
	ticker := time.NewTicker(sessionSaveInterval)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			if err := saveSession(auth); err != nil {
				log.Err(err).Msg("Failed to save session")
			}
		}
	}
}

// runDump proves the pairing end to end without the front end: connect, list
// conversations, print, exit.
func runDump(log zerolog.Logger) error {
	auth, err := loadSession()
	if err != nil {
		return err
	}
	store := openStore(log)
	defer store.Close()
	bridge := NewBridge(auth, log, NewHub(), store)
	defer bridge.Stop()

	ctx, cancel := context.WithTimeout(context.Background(), requestTimeout)
	defer cancel()
	if err = bridge.Start(ctx); err != nil {
		return err
	}
	conversations := bridge.Conversations(defaultConversationCount)
	encoder := json.NewEncoder(os.Stdout)
	encoder.SetIndent("", "  ")
	return encoder.Encode(conversations)
}

func runUnpair(log zerolog.Logger) error {
	auth, err := loadSession()
	if err != nil {
		return err
	}
	client := newClient(auth, log.With().Str("component", "libgm").Logger())
	if err = client.UnpairGaia(context.Background()); err != nil {
		log.Err(err).Msg("Failed to revoke pairing with Google; deleting the local session anyway")
	}
	path, err := sessionPath()
	if err != nil {
		return err
	}
	if err = os.Remove(path); err != nil {
		return fmt.Errorf("delete session: %w", err)
	}
	fmt.Fprintln(os.Stderr, "Unpaired.")
	return nil
}
