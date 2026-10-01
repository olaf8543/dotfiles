package main

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/rs/zerolog"
)

// fakeBackend answers protocol tests without touching Google.
type fakeBackend struct {
	conversations []Conversation
	messages      []Message
	sendErr       error
	sentText      string
	sentPath      string
	sentReplyTo   string
	mediaPath     string
	mediaErr      error
	// mediaAsked is the last media command as "<message> <index>", and
	// mediaGate, when set, holds every media command until it is closed.
	mediaAsked string
	mediaGate  chan struct{}
	// more and problem are what a messages command answers with, and
	// messagesBefore and messagesCached what the last one asked.
	more           bool
	problem        string
	messagesBefore *Cursor
	messagesCached bool
	// reacted records the last react command as
	// "<message> <emoji> add" or "<message> <emoji> remove".
	reacted string
	deleted string
	// reauths counts the retries asked for, and reauthErr is what each one
	// answers with.
	reauths   int
	reauthErr error
	// googleGate, when set, holds every messages command that goes to Google
	// until it is closed, the way a phone that is slow to answer does. A
	// cached read is the store's and does not wait.
	googleGate chan struct{}
	// sendGate, when set, holds every send until it is closed, and sentInOrder
	// is every text sent, in the order the sends ran. Guarded by sentMu,
	// since sends run on a goroutine of their own.
	sendGate    chan struct{}
	sentMu      sync.Mutex
	sentInOrder []string
}

func (f *fakeBackend) Name() string  { return accountGoogle }
func (f *fakeBackend) Label() string { return "Google" }
func (f *fakeBackend) Icon() string  { return "sms" }

func (f *fakeBackend) Status() Status {
	return Status{Paired: true, Connected: true, PhoneResponding: true}
}

func (f *fakeBackend) Conversations(count int) []Conversation {
	return f.conversations
}

func (f *fakeBackend) RefreshConversations(ctx context.Context, count int) ([]Conversation, error) {
	return f.conversations, nil
}

func (f *fakeBackend) Messages(ctx context.Context, conversationID string, count int, before *Cursor, cached bool) (MessagePage, error) {
	if f.googleGate != nil && !cached {
		<-f.googleGate
	}
	f.messagesBefore, f.messagesCached = before, cached
	return MessagePage{Messages: f.messages, More: f.more, Problem: f.problem}, nil
}

func (f *fakeBackend) Send(ctx context.Context, message Outgoing) (string, error) {
	if f.sendGate != nil {
		<-f.sendGate
	}
	f.sentMu.Lock()
	f.sentInOrder = append(f.sentInOrder, message.Text)
	f.sentMu.Unlock()
	f.sentText = message.Text
	f.sentPath = message.AttachmentPath
	f.sentReplyTo = message.ReplyTo
	return "tmp-1", f.sendErr
}

func (f *fakeBackend) React(ctx context.Context, conversationID, messageID, emoji string, remove bool) error {
	action := "add"
	if remove {
		action = "remove"
	}
	f.reacted = messageID + " " + emoji + " " + action
	return nil
}

func (f *fakeBackend) DeleteMessage(ctx context.Context, messageID string) error {
	f.deleted = messageID
	return nil
}

func (f *fakeBackend) FetchMedia(ctx context.Context, conversationID, messageID string, index int) (Media, error) {
	if f.mediaGate != nil {
		<-f.mediaGate
	}
	f.mediaAsked = fmt.Sprintf("%s %d", messageID, index)
	if f.mediaErr != nil {
		return Media{}, f.mediaErr
	}
	return Media{State: "ready", Path: f.mediaPath, Kind: "image"}, nil
}

func (f *fakeBackend) Reauth(ctx context.Context) error {
	f.reauths++
	return f.reauthErr
}

func (f *fakeBackend) MarkRead(ctx context.Context, conversationID, messageID string) error {
	return nil
}

// startTestServer runs a Server on a socket in a temp directory and returns a
// connected client.
func startTestServer(t *testing.T, bridge backend) (*bufio.Scanner, net.Conn, *Hub) {
	t.Helper()
	return startTestServerWith(t, newAccountSet(bridge))
}

func startTestServerWith(t *testing.T, accounts *accountSet) (*bufio.Scanner, net.Conn, *Hub) {
	t.Helper()
	hub := NewHub()
	path := filepath.Join(t.TempDir(), "test.sock")
	server, err := Listen(path, accounts, hub, zerolog.Nop())
	if err != nil {
		t.Fatalf("Listen: %v", err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	served := make(chan error, 1)
	go func() { served <- server.Serve(ctx) }()

	conn, err := net.Dial("unix", path)
	if err != nil {
		t.Fatalf("Dial: %v", err)
	}
	t.Cleanup(func() {
		_ = conn.Close()
		cancel()
		_ = server.Close()
		if err := <-served; err != nil {
			t.Errorf("Serve: %v", err)
		}
	})
	return bufio.NewScanner(conn), conn, hub
}

// readResponse reads lines until one carries the given request id, so a pushed
// event racing the reply cannot fail the test.
func readResponse(t *testing.T, lines *bufio.Scanner, id int64) Response {
	t.Helper()
	for lines.Scan() {
		var resp Response
		if err := json.Unmarshal(lines.Bytes(), &resp); err != nil {
			t.Fatalf("parse response %q: %v", lines.Text(), err)
		}
		if resp.ID == id {
			return resp
		}
	}
	t.Fatalf("no response for id %d: %v", id, lines.Err())
	return Response{}
}

// readResponses reads lines until every one of the ids has been answered, in
// whatever order the answers come.
func readResponses(t *testing.T, lines *bufio.Scanner, ids ...int64) map[int64]Response {
	t.Helper()
	wanted := make(map[int64]bool, len(ids))
	for _, id := range ids {
		wanted[id] = true
	}
	answered := make(map[int64]Response, len(ids))
	for len(answered) < len(ids) && lines.Scan() {
		var resp Response
		if err := json.Unmarshal(lines.Bytes(), &resp); err != nil {
			t.Fatalf("parse response %q: %v", lines.Text(), err)
		}
		if wanted[resp.ID] {
			answered[resp.ID] = resp
		}
	}
	if len(answered) < len(ids) {
		t.Fatalf("answered %d of ids %v: %v", len(answered), ids, lines.Err())
	}
	return answered
}

func request(t *testing.T, conn net.Conn, req Request) {
	t.Helper()
	if err := json.NewEncoder(conn).Encode(req); err != nil {
		t.Fatalf("write request: %v", err)
	}
}

func TestServerAnswersStatus(t *testing.T) {
	lines, conn, _ := startTestServer(t, &fakeBackend{})
	request(t, conn, Request{ID: 1, Cmd: "status"})

	resp := readResponse(t, lines, 1)
	if !resp.OK || resp.Status == nil || !resp.Status.Connected {
		t.Fatalf("got %+v", resp)
	}
}

func TestServerReturnsConversations(t *testing.T) {
	bridge := &fakeBackend{conversations: []Conversation{{ID: "c1", Name: "Ada"}}}
	lines, conn, _ := startTestServer(t, bridge)
	request(t, conn, Request{ID: 2, Cmd: "conversations", Limit: 10})

	resp := readResponse(t, lines, 2)
	if !resp.OK || len(resp.Conversations) != 1 || resp.Conversations[0].Name != "Ada" {
		t.Fatalf("got %+v", resp)
	}
}

func TestServerSendsText(t *testing.T) {
	bridge := &fakeBackend{}
	lines, conn, _ := startTestServer(t, bridge)
	request(t, conn, Request{ID: 3, Cmd: "send", Conversation: "c1", Text: "hello"})

	if resp := readResponse(t, lines, 3); !resp.OK {
		t.Fatalf("got %+v", resp)
	}
	if bridge.sentText != "hello" {
		t.Errorf("sent %q", bridge.sentText)
	}
}

func TestServerReportsSendFailure(t *testing.T) {
	bridge := &fakeBackend{sendErr: errors.New("phone offline")}
	lines, conn, _ := startTestServer(t, bridge)
	request(t, conn, Request{ID: 4, Cmd: "send", Conversation: "c1", Text: "hi"})

	resp := readResponse(t, lines, 4)
	if resp.OK || resp.Error != "phone offline" {
		t.Fatalf("got %+v", resp)
	}
}

func TestServerRejectsUnknownCommand(t *testing.T) {
	lines, conn, _ := startTestServer(t, &fakeBackend{})
	request(t, conn, Request{ID: 5, Cmd: "teleport"})

	resp := readResponse(t, lines, 5)
	if resp.OK || resp.Error == "" {
		t.Fatalf("got %+v", resp)
	}
}

func TestServerRejectsMalformedJSON(t *testing.T) {
	lines, conn, _ := startTestServer(t, &fakeBackend{})
	if _, err := io.WriteString(conn, "not json\n"); err != nil {
		t.Fatalf("write: %v", err)
	}

	resp := readResponse(t, lines, 0)
	if resp.OK || resp.Error == "" {
		t.Fatalf("got %+v", resp)
	}
}

func TestServerPushesEvents(t *testing.T) {
	lines, conn, hub := startTestServer(t, &fakeBackend{})
	// The subscription is registered as the connection is served, so wait for
	// a reply before publishing.
	request(t, conn, Request{ID: 6, Cmd: "status"})
	readResponse(t, lines, 6)

	if err := conn.SetReadDeadline(time.Now().Add(5 * time.Second)); err != nil {
		t.Fatalf("set deadline: %v", err)
	}
	hub.Publish(Event{Event: "message", Message: &Message{ID: "m1", Text: "ping"}})

	for lines.Scan() {
		var evt Event
		if err := json.Unmarshal(lines.Bytes(), &evt); err != nil {
			t.Fatalf("parse event %q: %v", lines.Text(), err)
		}
		if evt.Event == "" {
			continue
		}
		if evt.Message == nil || evt.Message.Text != "ping" {
			t.Fatalf("got %+v", evt)
		}
		return
	}
	t.Fatalf("no event pushed: %v", lines.Err())
}

func TestListenRefusesAnOccupiedSocket(t *testing.T) {
	path := filepath.Join(t.TempDir(), "busy.sock")
	first, err := Listen(path, newAccountSet(&fakeBackend{}), NewHub(), zerolog.Nop())
	if err != nil {
		t.Fatalf("first Listen: %v", err)
	}
	defer first.Close()
	go first.Serve(context.Background())

	if _, err = Listen(path, newAccountSet(&fakeBackend{}), NewHub(), zerolog.Nop()); err == nil {
		t.Fatal("expected the second Listen to refuse the occupied socket")
	}
}

func TestProtocolServesStdioStyleStream(t *testing.T) {
	// The same protocol a shell gets when it owns the daemon as a child.
	requests, writeRequests := io.Pipe()
	readResponses, responses := io.Pipe()
	hub := NewHub()
	protocol := NewProtocol(newAccountSet(&fakeBackend{conversations: []Conversation{{ID: "c1"}}}), hub, zerolog.Nop())

	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	served := make(chan struct{})
	go func() {
		defer close(served)
		protocol.ServeStream(ctx, requests, responses)
	}()

	if err := json.NewEncoder(writeRequests).Encode(Request{ID: 1, Cmd: "conversations"}); err != nil {
		t.Fatalf("write request: %v", err)
	}
	lines := bufio.NewScanner(readResponses)
	resp := readResponse(t, lines, 1)
	if !resp.OK || len(resp.Conversations) != 1 {
		t.Fatalf("got %+v", resp)
	}

	_ = writeRequests.Close()
	<-served
	_ = responses.Close()
}

func TestServerSendsAnAttachment(t *testing.T) {
	bridge := &fakeBackend{}
	lines, conn, _ := startTestServer(t, bridge)
	request(t, conn, Request{ID: 1, Cmd: "send", Conversation: "conv-1", Text: "look", Path: "/tmp/cat.jpg"})

	if resp := readResponse(t, lines, 1); !resp.OK {
		t.Fatalf("got %+v", resp)
	}
	if bridge.sentText != "look" || bridge.sentPath != "/tmp/cat.jpg" {
		t.Errorf("got text %q path %q", bridge.sentText, bridge.sentPath)
	}
}

func TestServerSendsAReply(t *testing.T) {
	bridge := &fakeBackend{}
	lines, conn, _ := startTestServer(t, bridge)
	request(t, conn, Request{ID: 1, Cmd: "send", Conversation: "conv-1", Text: "agreed", Reply: "m-7"})

	if resp := readResponse(t, lines, 1); !resp.OK {
		t.Fatalf("got %+v", resp)
	}
	if bridge.sentReplyTo != "m-7" {
		t.Errorf("replied to %q, want the message the panel named", bridge.sentReplyTo)
	}
}

func TestServerSendsWithoutAReplyByDefault(t *testing.T) {
	bridge := &fakeBackend{}
	lines, conn, _ := startTestServer(t, bridge)
	request(t, conn, Request{ID: 1, Cmd: "send", Conversation: "conv-1", Text: "hello"})

	if resp := readResponse(t, lines, 1); !resp.OK {
		t.Fatalf("got %+v", resp)
	}
	if bridge.sentReplyTo != "" {
		t.Errorf("replied to %q, want a message that answers nothing", bridge.sentReplyTo)
	}
}

func TestServerReacts(t *testing.T) {
	bridge := &fakeBackend{}
	lines, conn, _ := startTestServer(t, bridge)
	request(t, conn, Request{ID: 1, Cmd: "react", Conversation: "conv-1", Message: "msg-1", Emoji: "\U0001f44d"})
	if resp := readResponse(t, lines, 1); !resp.OK {
		t.Fatalf("got %+v", resp)
	}
	if want := "msg-1 \U0001f44d add"; bridge.reacted != want {
		t.Errorf("got %q, want %q", bridge.reacted, want)
	}

	request(t, conn, Request{ID: 2, Cmd: "react", Conversation: "conv-1", Message: "msg-1", Emoji: "\U0001f44d", Remove: true})
	if resp := readResponse(t, lines, 2); !resp.OK {
		t.Fatalf("got %+v", resp)
	}
	if want := "msg-1 \U0001f44d remove"; bridge.reacted != want {
		t.Errorf("got %q, want %q", bridge.reacted, want)
	}
}

func TestServerDeletesAMessage(t *testing.T) {
	bridge := &fakeBackend{}
	lines, conn, _ := startTestServer(t, bridge)
	request(t, conn, Request{ID: 1, Cmd: "delete", Message: "msg-7"})

	if resp := readResponse(t, lines, 1); !resp.OK {
		t.Fatalf("got %+v", resp)
	}
	if bridge.deleted != "msg-7" {
		t.Errorf("got %q, want msg-7", bridge.deleted)
	}
}

func TestServerAnswersMediaWithAPath(t *testing.T) {
	bridge := &fakeBackend{mediaPath: "/tmp/media/abc.jpg"}
	lines, conn, _ := startTestServer(t, bridge)
	request(t, conn, Request{ID: 1, Cmd: "media", Conversation: "c1", Message: "msg-1", Index: 1})

	resp := readResponse(t, lines, 1)
	if !resp.OK || resp.Path != "/tmp/media/abc.jpg" {
		t.Fatalf("got %+v", resp)
	}
	if resp.Media == nil || resp.Media.State != "ready" {
		t.Errorf("media: got %+v, want the attachment in its new state", resp.Media)
	}
	if bridge.mediaAsked != "msg-1 1" {
		t.Errorf("asked for %q, want the attachment by message and index", bridge.mediaAsked)
	}
}

// A download takes as long as the file is large, so the commands behind it
// must not wait for it.
func TestServerAnswersOtherCommandsWhileMediaDownloads(t *testing.T) {
	bridge := &fakeBackend{mediaPath: "/tmp/media/abc.jpg", mediaGate: make(chan struct{})}
	lines, conn, _ := startTestServer(t, bridge)
	// A media command answered serially would hold the status back for good.
	_ = conn.SetReadDeadline(time.Now().Add(5 * time.Second))
	request(t, conn, Request{ID: 1, Cmd: "media", Message: "msg-1"})
	request(t, conn, Request{ID: 2, Cmd: "status"})

	if resp := readResponse(t, lines, 2); !resp.OK {
		t.Fatalf("status: got %+v", resp)
	}
	close(bridge.mediaGate)
	if resp := readResponse(t, lines, 1); !resp.OK {
		t.Fatalf("media: got %+v", resp)
	}
}

// Opening a thread asks the store and Google at once. A phone that takes
// thirty seconds to answer must not hold back the store's page, nor anything
// else the panel asks for meanwhile.
func TestServerAnswersTheStoreWhileGoogleIsSlow(t *testing.T) {
	bridge := &fakeBackend{messages: []Message{{ID: "m1"}}, googleGate: make(chan struct{})}
	lines, conn, _ := startTestServer(t, bridge)
	answer := sync.OnceFunc(func() { close(bridge.googleGate) })
	// Registered after the server's, so it runs first: a test that fails
	// holding the gate would otherwise wait on the held command for good.
	t.Cleanup(answer)
	_ = conn.SetReadDeadline(time.Now().Add(5 * time.Second))
	request(t, conn, Request{ID: 1, Cmd: "messages", Conversation: "c1"})
	request(t, conn, Request{ID: 2, Cmd: "messages", Conversation: "c2", Cached: true})
	request(t, conn, Request{ID: 3, Cmd: "conversations"})

	answered := readResponses(t, lines, 2, 3)
	if resp := answered[2]; !resp.OK || len(resp.Messages) != 1 {
		t.Fatalf("cached read: got %+v", resp)
	}
	if resp := answered[3]; !resp.OK {
		t.Fatalf("conversations: got %+v", resp)
	}
	answer()
	if resp := readResponse(t, lines, 1); !resp.OK {
		t.Fatalf("Google read: got %+v", resp)
	}
}

// Two texts sent one after the other arrive in that order, however long the
// first takes, and reads are answered while they are on their way.
func TestServerSendsInTheOrderAskedWithoutHoldingReads(t *testing.T) {
	bridge := &fakeBackend{sendGate: make(chan struct{})}
	lines, conn, _ := startTestServer(t, bridge)
	deliver := sync.OnceFunc(func() { close(bridge.sendGate) })
	t.Cleanup(deliver)
	_ = conn.SetReadDeadline(time.Now().Add(5 * time.Second))
	for i := range 5 {
		request(t, conn, Request{ID: int64(i + 1), Cmd: "send", Conversation: "c1", Text: fmt.Sprint(i)})
	}
	request(t, conn, Request{ID: 6, Cmd: "status"})

	if resp := readResponse(t, lines, 6); !resp.OK {
		t.Fatalf("status: got %+v", resp)
	}
	deliver()
	for id, resp := range readResponses(t, lines, 1, 2, 3, 4, 5) {
		if !resp.OK {
			t.Fatalf("send %d: got %+v", id, resp)
		}
	}
	bridge.sentMu.Lock()
	defer bridge.sentMu.Unlock()
	if got := strings.Join(bridge.sentInOrder, " "); got != "0 1 2 3 4" {
		t.Errorf("sent %q, want the order they were asked in", got)
	}
}

func TestServerReportsAFailedMediaFetch(t *testing.T) {
	bridge := &fakeBackend{mediaErr: errors.New("no key")}
	lines, conn, _ := startTestServer(t, bridge)
	request(t, conn, Request{ID: 1, Cmd: "media", Message: "msg-1"})

	resp := readResponse(t, lines, 1)
	if resp.OK || resp.Error == "" {
		t.Fatalf("got %+v", resp)
	}
}

func TestServerReauthsAndAnswersWithTheStatus(t *testing.T) {
	bridge := &fakeBackend{}
	lines, conn, _ := startTestServer(t, bridge)
	request(t, conn, Request{ID: 1, Cmd: "reauth"})

	resp := readResponse(t, lines, 1)
	if !resp.OK || resp.Status == nil || !resp.Status.Connected {
		t.Fatalf("got %+v, want the recovered status back with the reply", resp)
	}
	if bridge.reauths != 1 {
		t.Errorf("reauthed %d times, want 1", bridge.reauths)
	}
}

func TestServerReportsAFailedReauth(t *testing.T) {
	bridge := &fakeBackend{reauthErr: errors.New("the browser has no Google session")}
	lines, conn, _ := startTestServer(t, bridge)
	request(t, conn, Request{ID: 1, Cmd: "reauth"})

	resp := readResponse(t, lines, 1)
	if resp.OK || !strings.Contains(resp.Error, "no Google session") {
		t.Fatalf("got %+v, want the reason the retry did not take", resp)
	}
}

// secondNetworkFake stands in for a network beside Google, so the routing the
// protocol does by account name can be tested with one network linked.
type secondNetworkFake struct {
	fakeBackend
}

func (f *secondNetworkFake) Name() string  { return accountSecond }
func (f *secondNetworkFake) Label() string { return "Second" }
func (f *secondNetworkFake) Icon() string  { return "chat" }

// accountSecond is that fake's wire name. Deliberately not a name any real
// backend answers to: what is under test is the routing, not the network.
const accountSecond = "second"

func TestServerListsItsAccountsInTabOrder(t *testing.T) {
	lines, conn, _ := startTestServerWith(t, newAccountSet(&fakeBackend{}, &secondNetworkFake{}))
	request(t, conn, Request{ID: 1, Cmd: "accounts"})

	resp := readResponse(t, lines, 1)
	if !resp.OK || len(resp.Accounts) != 2 {
		t.Fatalf("got %+v, want both networks", resp)
	}
	if resp.Accounts[0].Name != accountGoogle || resp.Accounts[1].Name != accountSecond {
		t.Errorf("got %+v, want Google first", resp.Accounts)
	}
	if resp.Accounts[1].Label != "Second" || resp.Accounts[1].Icon != "chat" {
		t.Errorf("got %+v, want the tab's own label and icon", resp.Accounts[1])
	}
}

func TestServerRoutesACommandToTheNamedAccount(t *testing.T) {
	google := &fakeBackend{conversations: []Conversation{{ID: "g1", Name: "Ada"}}}
	second := &secondNetworkFake{fakeBackend{conversations: []Conversation{{ID: "s1", Name: "Grace"}}}}
	lines, conn, _ := startTestServerWith(t, newAccountSet(google, second))

	request(t, conn, Request{ID: 1, Cmd: "conversations", Account: accountSecond})
	if resp := readResponse(t, lines, 1); !resp.OK || len(resp.Conversations) != 1 || resp.Conversations[0].Name != "Grace" {
		t.Fatalf("got %+v, want the second network's own list", resp)
	}

	// An unnamed account is Google, so a front end that predates the second
	// network still works.
	request(t, conn, Request{ID: 2, Cmd: "conversations"})
	if resp := readResponse(t, lines, 2); !resp.OK || len(resp.Conversations) != 1 || resp.Conversations[0].Name != "Ada" {
		t.Fatalf("got %+v, want Google's list for an unnamed account", resp)
	}
}

func TestServerRefusesAnAccountItDoesNotHave(t *testing.T) {
	lines, conn, _ := startTestServerWith(t, newAccountSet(&fakeBackend{}))
	request(t, conn, Request{ID: 1, Cmd: "conversations", Account: accountSecond})

	resp := readResponse(t, lines, 1)
	if resp.OK || !strings.Contains(resp.Error, accountSecond) {
		t.Fatalf("got %+v, want it named", resp)
	}
}

func TestServerPassesAHistoryReadThrough(t *testing.T) {
	bridge := &fakeBackend{messages: []Message{{ID: "m1"}}, more: true, problem: "Google said no"}
	lines, conn, _ := startTestServer(t, bridge)
	request(t, conn, Request{ID: 1, Cmd: "messages", Conversation: "c1", Before: &Cursor{ID: "m2", Timestamp: 20}})

	resp := readResponse(t, lines, 1)
	if !resp.OK || len(resp.Messages) != 1 {
		t.Fatalf("got %+v", resp)
	}
	if resp.More == nil || !*resp.More {
		t.Errorf("more: got %v, want true", resp.More)
	}
	if resp.Error != "Google said no" {
		t.Errorf("error: got %q, want the page's problem alongside the page", resp.Error)
	}
	if bridge.messagesBefore == nil || bridge.messagesBefore.ID != "m2" || bridge.messagesBefore.Timestamp != 20 {
		t.Errorf("before: got %+v", bridge.messagesBefore)
	}
}

// The start of a thread has to say so, so `more` is on the wire even when it
// is false.
func TestServerSaysWhenAThreadHasNoMore(t *testing.T) {
	bridge := &fakeBackend{}
	lines, conn, _ := startTestServer(t, bridge)
	request(t, conn, Request{ID: 1, Cmd: "messages", Conversation: "c1", Cached: true})

	resp := readResponse(t, lines, 1)
	if resp.More == nil || *resp.More {
		t.Errorf("more: got %v, want false", resp.More)
	}
	if !bridge.messagesCached {
		t.Error("the cached flag did not reach the backend")
	}
}
