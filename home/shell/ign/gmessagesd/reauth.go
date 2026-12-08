package main

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"time"

	"github.com/rs/zerolog"
)

// Keeping the session alive without asking the user for anything.
//
// The pairing does not expire, but the Google cookies it rides on do. The
// browser rotates `__Secure-1PSIDTS` on the order of every ten minutes, and the
// snapshot the daemon saved is invalid the moment it does, which Google answers
// with SESSION_COOKIE_INVALID on the next request of any kind.
//
// Two mechanisms, in that order of preference:
//
//   - Following. A ticker takes the browser's rotated cookies as they rotate,
//     so the session is replaced before Google ever rejects it. Cheap: one
//     sqlite read of a copied file, no request to Google, no reconnect, because
//     libgm reads the cookies out of AuthData on every request it makes.
//   - Healing. A rejection that got through anyway -- a rotation made while the
//     daemon was down, or one landing between two ticks -- takes the browser's
//     current cookies and reconnects with them.
//
// Only the second one existed before, which left the daemon broken for as long
// as it took the next rejection to arrive from a direction it was watching.

// cookieFollowInterval is how often the daemon checks whether the browser has
// rotated the session out from under it. Well inside Google's rotation period,
// and cheap enough at that rate to leave running for the shell's lifetime.
const cookieFollowInterval = time.Minute

// reauthWindow is how long a FAILED heal stands for. A failure inside the
// window met the same browser state this rejection would, so repeating it can
// only fail the same way. A success is not held on to: the session it built
// has since been rejected again, which makes the browser worth another look.
const reauthWindow = 2 * time.Minute

// errSameCookies is a heal refusing to reconnect on the cookies Google just
// rejected. Not a failure on its own -- an explicit retry goes on to reconnect
// anyway -- so it is a value callers test for rather than only report.
var errSameCookies = errors.New("the browser holds the same cookies Google rejected; open https://messages.google.com/web to refresh them, or run `gmessagesd login`")

// sessionRejectedMarkers are what Google's rejection looks like when the
// cookies are the problem rather than the request.
var sessionRejectedMarkers = []string{
	"session_cookie_invalid",
	"http 401",
	"invalid authentication credentials",
}

// looksLikeRejectedSession reports whether an error is Google saying the
// cookies are no longer good.
func looksLikeRejectedSession(err error) bool {
	if err == nil {
		return false
	}
	message := strings.ToLower(err.Error())
	for _, marker := range sessionRejectedMarkers {
		if strings.Contains(message, marker) {
			return true
		}
	}
	return false
}

// FollowBrowserCookies keeps the daemon's cookies level with the browser's
// until ctx ends. Started once, for the daemon's lifetime.
func (b *Bridge) FollowBrowserCookies(ctx context.Context) {
	ticker := time.NewTicker(cookieFollowInterval)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			b.takeRotatedCookies()
		}
	}
}

// takeRotatedCookies adopts the browser's cookies when they are the same Google
// account carrying a newer rotation.
//
// A browser signed into a different account is left alone. Switching accounts
// under a live pairing would break it, and that is not a decision a background
// tick gets to make -- `gmessagesd login` is where it belongs.
func (b *Bridge) takeRotatedCookies() {
	cookies, source, err := browserCookies()
	if err != nil {
		b.log.Debug().Err(err).Msg("Cannot read the browser's cookies this tick")
		return
	}
	if len(missingCookies(cookies)) > 0 || !b.isSameGoogleAccount(cookies) || !b.cookiesDiffer(cookies) {
		return
	}
	b.auth.SetCookies(cookies)
	b.sessionGeneration.Add(1)
	b.persistSession("the browser rotated the session cookies")
	// Worth saying out loud rather than at debug level: it is the mechanism
	// that keeps the session alive, it fires about as often as Google rotates,
	// and its absence from the log is how a broken follower would show.
	b.log.Info().Str("source", source).Msg("Took the browser's rotated session cookies")
}

// healSession takes the browser's current cookies and reconnects with them.
// A failure leaves the status saying what the user has to do instead.
//
// `seen` is the session generation the caller was on when Google rejected it.
// A generation that has moved past it means the session was already replaced --
// by another caller's heal, or by the follower taking a rotation -- and this
// caller has nothing to do but use the new one. That is what keeps one
// rotation, which is rejected from several directions at once, from being
// answered several times over.
func (b *Bridge) healSession(reason string, seen uint64) error {
	b.healMu.Lock()
	defer b.healMu.Unlock()
	if b.sessionGeneration.Load() != seen {
		return nil
	}
	if outcome, recent := b.recentFailure(); recent {
		return outcome
	}

	log := b.log.With().Str("reason", reason).Logger()
	err := b.takeBrowserSession(log)
	b.lastHeal = time.Now()
	b.lastHealErr = err
	if err == nil {
		b.sessionGeneration.Add(1)
	}
	return err
}

// Reauth is the panel's retry: take the browser's cookies if they have moved
// on, and build a fresh connection either way.
//
// Reconnecting even on the cookies it already has is the difference between
// this and the automatic heal, which refuses that case. A rejection answered by
// the same cookies would only be rejected again, so the automatic path is right
// to stop; a person pressing retry is saying something else -- that they have
// just signed in, or that the connection rather than the session is what is
// wrong -- and a fresh connection is cheap enough to spend on being told so.
func (b *Bridge) Reauth(ctx context.Context) error {
	b.healMu.Lock()
	defer b.healMu.Unlock()
	b.lastHeal = time.Time{}
	b.lastHealErr = nil

	source, adoptErr := b.adoptBrowserCookies()
	if adoptErr == nil {
		b.log.Info().Str("source", source).Msg("Retry took the browser's cookies")
	} else {
		b.log.Warn().Err(adoptErr).Msg("Retry is reconnecting on the cookies it already has")
	}
	if err := b.reconnect(ctx); err != nil {
		b.setStatusError(retryFailureMessage(err, adoptErr))
		return err
	}
	b.sessionGeneration.Add(1)
	b.clearStatusError()
	return nil
}

// retryFailureMessage says why a retry did not take, naming what stopped it
// from trying fresh cookies when that is the more useful half of the answer.
func retryFailureMessage(reconnectErr, adoptErr error) string {
	if adoptErr != nil && looksLikeRejectedSession(reconnectErr) {
		return adoptErr.Error()
	}
	return fmt.Sprintf("reconnect: %v; run `gmessagesd login`", reconnectErr)
}

// takeBrowserSession is one attempt: the browser's cookies, then a connection
// built with them.
func (b *Bridge) takeBrowserSession(log zerolog.Logger) error {
	source, err := b.adoptBrowserCookies()
	if err != nil {
		log.Warn().Err(err).Msg("Cannot take the browser's cookies")
		b.setStatusError(err.Error())
		return err
	}
	ctx, cancel := context.WithTimeout(context.Background(), requestTimeout)
	defer cancel()
	if err = b.reconnect(ctx); err != nil {
		log.Err(err).Str("source", source).Msg("Reconnect with the browser's cookies failed")
		b.setStatusError(fmt.Sprintf("reconnect: %v; run `gmessagesd login`", err))
		return err
	}
	log.Info().Str("source", source).Msg("Reconnected with the browser's current cookies")
	return nil
}

// recentFailure is the last attempt's error, when it failed recently enough
// that repeating it would meet the same browser state.
func (b *Bridge) recentFailure() (error, bool) {
	if b.lastHealErr == nil || b.lastHeal.IsZero() || time.Since(b.lastHeal) >= reauthWindow {
		return nil, false
	}
	return b.lastHealErr, true
}

// adoptBrowserCookies replaces the session's cookies with the browser's, and
// says where they came from. It refuses the cookies it already has: they are
// the ones Google just rejected, so reconnecting with them would only fail
// again, and the user is the one who has to sign in.
func (b *Bridge) adoptBrowserCookies() (string, error) {
	cookies, source, err := browserCookies()
	if err != nil {
		return "", fmt.Errorf("%v; run `gmessagesd cookies --paste`", err)
	}
	if missing := missingCookies(cookies); len(missing) > 0 {
		return "", fmt.Errorf("the browser has no Google session (missing %s); sign in there", strings.Join(missing, ", "))
	}
	if !b.cookiesDiffer(cookies) {
		return "", errSameCookies
	}
	b.auth.SetCookies(cookies)
	b.persistSession("cookies taken from the browser")
	return source, nil
}

// cookiesDiffer reports whether the browser is holding a different session than
// the daemon is, which is the only case where reconnecting can help.
func (b *Bridge) cookiesDiffer(fresh map[string]string) bool {
	b.auth.CookiesLock.RLock()
	defer b.auth.CookiesLock.RUnlock()
	for _, name := range sessionCookies {
		if b.auth.Cookies[name] != fresh[name] {
			return true
		}
	}
	return false
}

// isSameGoogleAccount reports whether a cookie set names the account the daemon
// is paired to. Only the cookies Google does not rotate are compared, so a
// rotation reads as the same account rather than as a different one.
func (b *Bridge) isSameGoogleAccount(fresh map[string]string) bool {
	b.auth.CookiesLock.RLock()
	defer b.auth.CookiesLock.RUnlock()
	for _, name := range requiredCookies {
		if b.auth.Cookies[name] != fresh[name] {
			return false
		}
	}
	return true
}

// reconnect drops the connection Google rejected and builds a new one, then
// re-reads the thread list so the panel is not left with the cache from before.
func (b *Bridge) reconnect(ctx context.Context) error {
	b.client.Disconnect()
	if err := b.client.Connect(b.longPollContext()); err != nil {
		return err
	}
	b.setPaired(true)
	b.setConnected(true)
	if _, err := b.refreshConversations(ctx, defaultConversationCount); err != nil {
		return fmt.Errorf("list conversations: %w", err)
	}
	return nil
}

// retryingAfterHeal runs a Google call, and on the one error a fresh session
// fixes -- Google rejecting the cookies -- heals and runs it once more.
//
// Every read and write the front end asks for goes through this. A rotation
// lands on whichever call comes next, and the panel must not be the thing left
// reporting it.
func retryingAfterHeal[T any](b *Bridge, reason string, call func() (T, error)) (T, error) {
	generation := b.sessionGeneration.Load()
	result, err := call()
	if err == nil || !looksLikeRejectedSession(err) {
		return result, err
	}
	if healErr := b.healSession(reason, generation); healErr != nil {
		var nothing T
		return nothing, fmt.Errorf("%w; %v", err, healErr)
	}
	return call()
}

// nothingToReturn adapts a call with no result to retryingAfterHeal, so a
// command that only reports success heals the same way a read does.
func nothingToReturn(call func() error) func() (struct{}, error) {
	return func() (struct{}, error) { return struct{}{}, call() }
}
