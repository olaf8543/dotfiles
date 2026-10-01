package main

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"sync"
	"time"

	"github.com/rs/zerolog"
)

// requestTimeout bounds one front-end command, so a phone that never answers
// cannot wedge the connection.
const requestTimeout = 30 * time.Second

// maxRequestBytes caps one JSON line. A text message is the largest thing the
// front end sends, so this is generous.
const maxRequestBytes = 1024 * 1024

// backend is one network the daemon carries: the slice of it the protocol
// needs, so a network can be tested without a connection and so a second one
// plugs in without the protocol knowing anything about it.
type backend interface {
	// Name is the wire name every command carries. Example: "google".
	Name() string
	// Label is what the panel's tab says. Example: "Google".
	Label() string
	// Icon is the Material symbol on the tab. Example: "chat".
	Icon() string
	Status() Status
	Conversations(count int) []Conversation
	RefreshConversations(ctx context.Context, count int) ([]Conversation, error)
	// Messages is one page of a thread: the newest from the network, the
	// newest from the store alone when cached is set, or the page older than
	// before.
	Messages(ctx context.Context, conversationID string, count int, before *Cursor, cached bool) (MessagePage, error)
	Send(ctx context.Context, message Outgoing) (string, error)
	React(ctx context.Context, conversationID, messageID, emoji string, remove bool) error
	DeleteMessage(ctx context.Context, messageID string) error
	// FetchMedia downloads one attachment of a message, by its place among
	// the message's attachments, and returns it in its new state.
	FetchMedia(ctx context.Context, conversationID, messageID string, index int) (Media, error)
	MarkRead(ctx context.Context, conversationID, messageID string) error
	// Reauth rebuilds the account's session on demand, for the panel's retry.
	Reauth(ctx context.Context) error
}

// MessagePage is one page of a thread, oldest first.
type MessagePage struct {
	Messages []Message
	// More is false once the page reaches the start of the thread.
	More bool
	// Problem is a failure that left the page short rather than empty, such
	// as Google refusing to fill a gap in older history.
	Problem string
}

// Outgoing is one message on its way out: what to send, where, and what it is
// a reply to. A message with neither text nor an attachment is nothing to send.
type Outgoing struct {
	ConversationID string
	Text           string
	// AttachmentPath is a file to send alongside the text, or "" for none.
	// Example: "/home/oh/cat.jpg".
	AttachmentPath string
	// ReplyTo is the message being replied to, by its id, or "" for a message
	// that replies to nothing.
	ReplyTo string
}

// accountSet is the networks one daemon carries, in the order the panel tabs
// through them.
type accountSet struct {
	inOrder []backend
	byName  map[string]backend
}

func newAccountSet(backends ...backend) *accountSet {
	set := &accountSet{inOrder: backends, byName: make(map[string]backend, len(backends))}
	for _, account := range backends {
		set.byName[account.Name()] = account
	}
	return set
}

// lookup is the network a command is for. An unnamed account is Google, so a
// front end that predates the second network still works.
func (a *accountSet) lookup(name string) (backend, error) {
	if name == "" {
		name = accountGoogle
	}
	if account, ok := a.byName[name]; ok {
		return account, nil
	}
	return nil, fmt.Errorf("no %s account on this daemon", name)
}

// describe is what the panel builds its tabs from.
func (a *accountSet) describe() []Account {
	described := make([]Account, len(a.inOrder))
	for i, account := range a.inOrder {
		described[i] = Account{
			Name:   account.Name(),
			Label:  account.Label(),
			Icon:   account.Icon(),
			Status: account.Status(),
		}
	}
	return described
}

// Protocol speaks newline-delimited JSON over one bidirectional stream: one
// Response per Request, plus an unsolicited Event stream. The transport is
// either a unix socket connection or the daemon's own stdio.
type Protocol struct {
	accounts *accountSet
	hub      *Hub
	log      zerolog.Logger
}

func NewProtocol(accounts *accountSet, hub *Hub, log zerolog.Logger) *Protocol {
	return &Protocol{accounts: accounts, hub: hub, log: log}
}

// ServeStream runs one front end to completion: until the reader ends, the
// writer fails, or ctx is cancelled.
func (p *Protocol) ServeStream(ctx context.Context, in io.Reader, out io.Writer) {
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()

	writes := newLockedWriter(out)
	events, unsubscribe := p.hub.Subscribe()
	defer unsubscribe()

	// Push events for as long as this front end is attached. It shares the
	// stream with the request loop through the write lock, and stops when
	// either the context is cancelled or unsubscribe closes the channel, both
	// of which are guaranteed before ServeStream returns.
	pushed := make(chan struct{})
	go func() {
		defer close(pushed)
		p.pushEvents(ctx, writes, events)
	}()

	p.readRequests(ctx, in, writes)
	cancel()
	unsubscribe()
	<-pushed
}

func (p *Protocol) pushEvents(ctx context.Context, writes *lockedWriter, events <-chan Event) {
	for {
		select {
		case <-ctx.Done():
			return
		case evt, ok := <-events:
			if !ok {
				return
			}
			if err := writes.WriteJSON(evt); err != nil {
				return
			}
		}
	}
}

// readRequests answers every command on a goroutine of its own, so nothing
// waits on what was asked before it. A read of the newest page goes to the
// phone, which can take the whole requestTimeout to answer, and a store read
// queued behind it would draw nothing until then. The panel matches answers to
// commands by id, so the order they come back in does not matter.
//
// The exception is a change, which runs in order on one goroutine: two texts
// sent one after the other must reach the thread in that order, and so must
// an add and a remove of the same reaction.
func (p *Protocol) readRequests(ctx context.Context, in io.Reader, writes *lockedWriter) {
	var answering sync.WaitGroup
	defer answering.Wait()

	changes := make(chan Request, 64)
	defer close(changes)
	answering.Go(func() {
		for req := range changes {
			_ = writes.WriteJSON(p.answer(ctx, req))
		}
	})

	lines := bufio.NewScanner(in)
	lines.Buffer(make([]byte, 0, 64*1024), maxRequestBytes)
	for lines.Scan() {
		if ctx.Err() != nil {
			return
		}
		var req Request
		if err := json.Unmarshal(lines.Bytes(), &req); err != nil {
			_ = writes.WriteJSON(Response{OK: false, Error: fmt.Sprintf("bad request: %v", err)})
			continue
		}
		if isChange(req.Cmd) {
			changes <- req
			continue
		}
		answering.Go(func() {
			_ = writes.WriteJSON(p.answer(ctx, req))
		})
	}
	if err := lines.Err(); err != nil && !errors.Is(err, io.EOF) {
		p.log.Debug().Err(err).Msg("Front end connection ended")
	}
}

// isChange is a command that changes the account rather than reads it, which
// readRequests runs in the order asked.
func isChange(cmd string) bool {
	switch cmd {
	case "send", "react", "delete", "markRead", "reauth":
		return true
	}
	return false
}

// slowAnswer is how long a command may take before its answer is logged, so a
// slow panel can be told apart into a slow phone and a slow daemon.
const slowAnswer = 2 * time.Second

// answer is handle, timed.
func (p *Protocol) answer(ctx context.Context, req Request) Response {
	started := time.Now()
	resp := p.handle(ctx, req)
	if took := time.Since(started); took >= slowAnswer {
		p.log.Info().Str("cmd", req.Cmd).Bool("cached", req.Cached).Bool("ok", resp.OK).
			Dur("took", took).Msg("Answered a command slowly")
	}
	return resp
}

func (p *Protocol) handle(ctx context.Context, req Request) Response {
	ctx, cancel := context.WithTimeout(ctx, requestTimeout)
	defer cancel()

	fail := func(err error) Response {
		return Response{ID: req.ID, OK: false, Error: err.Error()}
	}
	// The one command that is about every network rather than about one.
	if req.Cmd == "accounts" {
		return Response{ID: req.ID, OK: true, Accounts: p.accounts.describe()}
	}
	account, err := p.accounts.lookup(req.Account)
	if err != nil {
		return fail(err)
	}

	switch req.Cmd {
	case "status":
		status := account.Status()
		return Response{ID: req.ID, OK: true, Status: &status}
	case "conversations":
		return Response{ID: req.ID, OK: true, Conversations: account.Conversations(req.Limit)}
	case "refresh":
		conversations, err := account.RefreshConversations(ctx, req.Limit)
		if err != nil {
			return fail(err)
		}
		return Response{ID: req.ID, OK: true, Conversations: conversations}
	case "messages":
		page, err := account.Messages(ctx, req.Conversation, req.Limit, req.Before, req.Cached)
		if err != nil {
			return fail(err)
		}
		// A page that came back short says why alongside what it has, so the
		// panel can draw both.
		return Response{ID: req.ID, OK: true, Messages: page.Messages, More: &page.More, Error: page.Problem}
	case "send":
		outgoing := Outgoing{
			ConversationID: req.Conversation,
			Text:           req.Text,
			AttachmentPath: req.Path,
			ReplyTo:        req.Reply,
		}
		if _, err := account.Send(ctx, outgoing); err != nil {
			return fail(err)
		}
		return Response{ID: req.ID, OK: true}
	case "react":
		if err := account.React(ctx, req.Conversation, req.Message, req.Emoji, req.Remove); err != nil {
			return fail(err)
		}
		return Response{ID: req.ID, OK: true}
	case "delete":
		if err := account.DeleteMessage(ctx, req.Message); err != nil {
			return fail(err)
		}
		return Response{ID: req.ID, OK: true}
	case "media":
		media, err := account.FetchMedia(ctx, req.Conversation, req.Message, req.Index)
		if err != nil {
			return fail(err)
		}
		return Response{ID: req.ID, OK: true, Path: media.Path, Media: &media}
	case "markRead":
		if err := account.MarkRead(ctx, req.Conversation, req.Message); err != nil {
			return fail(err)
		}
		return Response{ID: req.ID, OK: true}
	case "reauth":
		if err := account.Reauth(ctx); err != nil {
			return fail(err)
		}
		// The status comes back with it, so the panel can paint the recovered
		// session from the reply rather than waiting on the pushed event.
		status := account.Status()
		return Response{ID: req.ID, OK: true, Status: &status}
	default:
		return fail(fmt.Errorf("unknown command %q", req.Cmd))
	}
}

// lockedWriter serialises the request-response loop and the event pusher onto
// one stream, so their JSON lines cannot interleave.
type lockedWriter struct {
	mu      sync.Mutex
	encoder *json.Encoder
}

func newLockedWriter(w io.Writer) *lockedWriter {
	return &lockedWriter{encoder: json.NewEncoder(w)}
}

func (l *lockedWriter) WriteJSON(value any) error {
	l.mu.Lock()
	defer l.mu.Unlock()
	return l.encoder.Encode(value)
}
