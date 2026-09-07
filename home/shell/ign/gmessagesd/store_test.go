package main

import (
	"errors"
	"path/filepath"
	"testing"

	"github.com/rs/zerolog"

	"go.mau.fi/mautrix-gmessages/pkg/libgm/gmproto"
)

func newTestStore(t *testing.T) *Store {
	t.Helper()
	store, err := OpenStore(filepath.Join(t.TempDir(), "messages.db"))
	if err != nil {
		t.Fatalf("open store: %v", err)
	}
	t.Cleanup(func() { store.Close() })
	return store
}

func TestStoreReadsConversationsBackInPanelOrder(t *testing.T) {
	store := newTestStore(t)
	err := store.PutConversations("google", []Conversation{
		{ID: "c1", Name: "Ada", Timestamp: 100},
		{ID: "c2", Name: "Grace", Timestamp: 300},
		{ID: "c3", Name: "Pinned", Timestamp: 1, Pinned: true},
	})
	if err != nil {
		t.Fatalf("put conversations: %v", err)
	}

	convs, err := store.Conversations("google", 0)
	if err != nil {
		t.Fatalf("read conversations: %v", err)
	}
	var order []string
	for _, conv := range convs {
		order = append(order, conv.ID)
	}
	if want := []string{"c3", "c2", "c1"}; !equalStrings(order, want) {
		t.Errorf("got %v, want %v: pinned first, then newest first", order, want)
	}
}

func TestStoreKeepsAccountsApart(t *testing.T) {
	store := newTestStore(t)
	if err := store.PutConversations("google", []Conversation{{ID: "c1", Name: "Ada"}}); err != nil {
		t.Fatalf("put google: %v", err)
	}
	// The same thread id on a second network is a different thread. Nothing
	// stops two networks from naming one thread the same.
	if err := store.PutConversations("second", []Conversation{{ID: "c1", Name: "Grace"}}); err != nil {
		t.Fatalf("put second network: %v", err)
	}

	convs, err := store.Conversations("second", 0)
	if err != nil {
		t.Fatalf("read: %v", err)
	}
	if len(convs) != 1 || convs[0].Name != "Grace" {
		t.Errorf("got %+v, want only the second network's own thread", convs)
	}
}

// Google re-sends a whole message as its reactions and its delivery status
// change, so the same id arriving again is one bubble updated.
func TestStoreUpdatesAMessageInPlace(t *testing.T) {
	store := newTestStore(t)
	sent := Message{ID: "m1", ConversationID: "c1", Text: "hi", Timestamp: 10, Outgoing: true, Status: "OUTGOING_SENDING"}
	if err := store.PutMessages("google", []Message{sent}); err != nil {
		t.Fatalf("put: %v", err)
	}
	sent.Status = "OUTGOING_DISPLAYED"
	sent.Reactions = []Reaction{{Emoji: "\U0001f44d", Count: 1, Mine: true}}
	if err := store.PutMessages("google", []Message{sent}); err != nil {
		t.Fatalf("update: %v", err)
	}

	messages, err := store.Messages("google", "c1", 0)
	if err != nil {
		t.Fatalf("read: %v", err)
	}
	if len(messages) != 1 {
		t.Fatalf("got %d messages, want the one updated in place", len(messages))
	}
	if messages[0].Status != "OUTGOING_DISPLAYED" || len(messages[0].Reactions) != 1 {
		t.Errorf("got %+v, want the update applied", messages[0])
	}
}

func TestStoreReadsMessagesOldestFirst(t *testing.T) {
	store := newTestStore(t)
	err := store.PutMessages("google", []Message{
		{ID: "m3", ConversationID: "c1", Timestamp: 300},
		{ID: "m1", ConversationID: "c1", Timestamp: 100},
		{ID: "m2", ConversationID: "c1", Timestamp: 200},
		{ID: "other", ConversationID: "c2", Timestamp: 400},
	})
	if err != nil {
		t.Fatalf("put: %v", err)
	}

	messages, err := store.Messages("google", "c1", 0)
	if err != nil {
		t.Fatalf("read: %v", err)
	}
	var order []string
	for _, message := range messages {
		order = append(order, message.ID)
	}
	if want := []string{"m1", "m2", "m3"}; !equalStrings(order, want) {
		t.Errorf("got %v, want %v: reading order, and only this thread", order, want)
	}
}

// A count is how many of the NEWEST to read, not the oldest, because that is
// what a thread view opens on.
func TestStoreCountTakesTheNewestMessages(t *testing.T) {
	store := newTestStore(t)
	err := store.PutMessages("google", []Message{
		{ID: "m1", ConversationID: "c1", Timestamp: 100},
		{ID: "m2", ConversationID: "c1", Timestamp: 200},
		{ID: "m3", ConversationID: "c1", Timestamp: 300},
	})
	if err != nil {
		t.Fatalf("put: %v", err)
	}

	messages, err := store.Messages("google", "c1", 2)
	if err != nil {
		t.Fatalf("read: %v", err)
	}
	var order []string
	for _, message := range messages {
		order = append(order, message.ID)
	}
	if want := []string{"m2", "m3"}; !equalStrings(order, want) {
		t.Errorf("got %v, want %v", order, want)
	}
}

func TestStoreRoundTripsMediaAndReactions(t *testing.T) {
	store := newTestStore(t)
	stored := Message{
		ID: "m1", ConversationID: "c1", Timestamp: 1,
		Media:     []Media{{ID: "media-1", Kind: "image", Name: "cat.jpg", Width: 800, Height: 600, Size: 1234}},
		Reactions: []Reaction{{Emoji: "❤️", Count: 2, Mine: true}},
	}
	if err := store.PutMessages("google", []Message{stored}); err != nil {
		t.Fatalf("put: %v", err)
	}

	messages, err := store.Messages("google", "c1", 0)
	if err != nil || len(messages) != 1 {
		t.Fatalf("got (%v, %v)", messages, err)
	}
	got := messages[0]
	if len(got.Media) != 1 || got.Media[0].Name != "cat.jpg" || got.Media[0].Width != 800 {
		t.Errorf("media came back as %+v", got.Media)
	}
	if len(got.Reactions) != 1 || got.Reactions[0].Count != 2 || !got.Reactions[0].Mine {
		t.Errorf("reactions came back as %+v", got.Reactions)
	}
}

// An absent list must read back absent rather than as a JSON "null" that fails
// to parse on the way out.
func TestStoreRoundTripsAMessageWithNoLists(t *testing.T) {
	store := newTestStore(t)
	if err := store.PutMessages("google", []Message{{ID: "m1", ConversationID: "c1", Text: "plain"}}); err != nil {
		t.Fatalf("put: %v", err)
	}
	messages, err := store.Messages("google", "c1", 0)
	if err != nil {
		t.Fatalf("read: %v", err)
	}
	if len(messages) != 1 || len(messages[0].Media) != 0 || len(messages[0].Reactions) != 0 {
		t.Errorf("got %+v, want a message with neither list", messages)
	}
}

func TestStoreDeletesAMessage(t *testing.T) {
	store := newTestStore(t)
	if err := store.PutMessages("google", []Message{{ID: "m1", ConversationID: "c1"}}); err != nil {
		t.Fatalf("put: %v", err)
	}
	if err := store.DeleteMessage("google", "m1"); err != nil {
		t.Fatalf("delete: %v", err)
	}
	messages, err := store.Messages("google", "c1", 0)
	if err != nil {
		t.Fatalf("read: %v", err)
	}
	if len(messages) != 0 {
		t.Errorf("got %+v, want the thread emptied", messages)
	}
}

// Reopening is the case the store exists for: nothing asked Google, and the
// threads are still there.
func TestStoreSurvivesReopening(t *testing.T) {
	path := filepath.Join(t.TempDir(), "messages.db")
	first, err := OpenStore(path)
	if err != nil {
		t.Fatalf("open: %v", err)
	}
	if err = first.PutConversations("second", []Conversation{{ID: "c1", Name: "Ada"}}); err != nil {
		t.Fatalf("put: %v", err)
	}
	if err = first.Close(); err != nil {
		t.Fatalf("close: %v", err)
	}

	second, err := OpenStore(path)
	if err != nil {
		t.Fatalf("reopen: %v", err)
	}
	defer second.Close()
	convs, err := second.Conversations("second", 0)
	if err != nil || len(convs) != 1 || convs[0].Name != "Ada" {
		t.Errorf("got (%+v, %v), want the thread still there", convs, err)
	}
}

func TestStoreRoundTripsTheMessageAReplyAnswers(t *testing.T) {
	store := newTestStore(t)
	if err := store.PutMessages("google", []Message{
		{ID: "m1", ConversationID: "c1", Text: "draft at 8?"},
		{ID: "m2", ConversationID: "c1", Text: "works for me", ReplyTo: "m1"},
	}); err != nil {
		t.Fatalf("put: %v", err)
	}

	messages, err := store.Messages("google", "c1", 0)
	if err != nil || len(messages) != 2 {
		t.Fatalf("got (%+v, %v), want both messages", messages, err)
	}
	if messages[0].ReplyTo != "" {
		t.Errorf("got %q, want nothing on the message that answers nothing", messages[0].ReplyTo)
	}
	if messages[1].ReplyTo != "m1" {
		t.Errorf("got %q, want the message the reply answers", messages[1].ReplyTo)
	}
}

// A database made before a column existed is opened by this version, which is
// what every machine with a store on it does once.
func TestStoreAddsAColumnToAnOlderDatabase(t *testing.T) {
	path := filepath.Join(t.TempDir(), "messages.db")
	older, err := OpenStore(path)
	if err != nil {
		t.Fatalf("open: %v", err)
	}
	if _, err = older.db.Exec(`ALTER TABLE messages DROP COLUMN reply_to`); err != nil {
		t.Fatalf("make the database older: %v", err)
	}
	if err = older.db.Close(); err != nil {
		t.Fatalf("close: %v", err)
	}

	store, err := OpenStore(path)
	if err != nil {
		t.Fatalf("reopen: %v", err)
	}
	defer store.Close()
	if err = store.PutMessages("google", []Message{{ID: "m2", ConversationID: "c1", ReplyTo: "m1"}}); err != nil {
		t.Fatalf("put: %v", err)
	}
	messages, err := store.Messages("google", "c1", 0)
	if err != nil || len(messages) != 1 || messages[0].ReplyTo != "m1" {
		t.Errorf("got (%+v, %v), want the reply stored in the added column", messages, err)
	}
}

func equalStrings(got, want []string) bool {
	if len(got) != len(want) {
		return false
	}
	for i := range got {
		if got[i] != want[i] {
			return false
		}
	}
	return true
}

// The bridge's own use of the store: a read Google refuses answers from the
// last good copy rather than with an empty panel.
func newStoredBridge(t *testing.T) *Bridge {
	t.Helper()
	hub := NewHub()
	return &Bridge{log: zerolog.Nop(), hub: hub, store: newTestStore(t), statusHolder: newStatusHolder(accountGoogle, hub)}
}

func TestBridgeAnswersARejectedThreadListFromTheStore(t *testing.T) {
	bridge := newStoredBridge(t)
	if err := bridge.store.PutConversations(accountGoogle, []Conversation{{ID: "c1", Name: "Ada"}}); err != nil {
		t.Fatalf("put: %v", err)
	}

	rejection := errors.New("HTTP 401: 16: Request had invalid authentication credentials")
	convs, err := bridge.storedConversations(50, rejection)
	if err != nil {
		t.Fatalf("got %v, want the stored list", err)
	}
	if len(convs) != 1 || convs[0].Name != "Ada" {
		t.Errorf("got %+v, want the stored thread", convs)
	}
}

// An empty store has nothing better to offer, so Google's own failure is what
// the panel gets to see.
func TestBridgeKeepsTheFailureWhenTheStoreIsEmpty(t *testing.T) {
	bridge := newStoredBridge(t)
	rejection := errors.New("HTTP 401: 16: Request had invalid authentication credentials")

	if _, err := bridge.storedConversations(50, rejection); !errors.Is(err, rejection) {
		t.Errorf("got %v, want Google's rejection", err)
	}
	if _, err := bridge.storedMessages("c1", 50, rejection); !errors.Is(err, rejection) {
		t.Errorf("got %v, want Google's rejection", err)
	}
}

func TestBridgeAnswersARejectedThreadFromTheStore(t *testing.T) {
	bridge := newStoredBridge(t)
	if err := bridge.store.PutMessages(accountGoogle, []Message{{ID: "m1", ConversationID: "c1", Text: "hi"}}); err != nil {
		t.Fatalf("put: %v", err)
	}

	messages, err := bridge.storedMessages("c1", 50, errors.New("HTTP 401: 16"))
	if err != nil {
		t.Fatalf("got %v, want the stored thread", err)
	}
	if len(messages) != 1 || messages[0].Text != "hi" {
		t.Errorf("got %+v, want the stored message", messages)
	}
}

// A daemon that has read nothing from Google this run paints what it had last
// run rather than an empty inbox.
func TestBridgeConversationsFallBackToTheStore(t *testing.T) {
	bridge := newStoredBridge(t)
	bridge.conversations = map[string]*gmproto.Conversation{}
	if err := bridge.store.PutConversations(accountGoogle, []Conversation{{ID: "c1", Name: "Ada"}}); err != nil {
		t.Fatalf("put: %v", err)
	}

	convs := bridge.Conversations(50)
	if len(convs) != 1 || convs[0].Name != "Ada" {
		t.Errorf("got %+v, want the stored thread", convs)
	}
}

// A daemon whose database would not open still serves Google from the wire.
func TestBridgeWithoutAStoreDoesNotPanic(t *testing.T) {
	hub := NewHub()
	bridge := &Bridge{log: zerolog.Nop(), hub: hub, conversations: map[string]*gmproto.Conversation{}, statusHolder: newStatusHolder(accountGoogle, hub)}
	if convs := bridge.Conversations(50); len(convs) != 0 {
		t.Errorf("got %+v, want nothing", convs)
	}
	bridge.rememberConversations([]Conversation{{ID: "c1"}})
	bridge.rememberMessages([]Message{{ID: "m1"}})
}
