package main

import (
	"testing"
	"time"

	"github.com/rs/zerolog"

	"go.mau.fi/mautrix-gmessages/pkg/libgm/gmproto"
)

// typingBridge is a Bridge with nothing but the parts a typing notice touches.
// The nil client is what proves the cached read never reaches the network: a
// fetch would panic. The nil store is merely unused, not a guard -- every
// *Store method answers nil for a nil receiver, so a write would pass.
func typingBridge(hub *Hub, convs ...*gmproto.Conversation) *Bridge {
	cached := make(map[string]*gmproto.Conversation, len(convs))
	for _, conv := range convs {
		cached[conv.GetConversationID()] = conv
	}
	return &Bridge{
		log:           zerolog.Nop(),
		hub:           hub,
		conversations: cached,
		statusHolder:  newStatusHolder(accountGoogle, hub),
	}
}

// nextEvent is the next push, or a failure if none arrives. The hub is
// buffered, so a published event is already waiting.
func nextEvent(t *testing.T, events <-chan Event) Event {
	t.Helper()
	select {
	case evt := <-events:
		return evt
	case <-time.After(time.Second):
		t.Fatal("got no event, want one pushed")
		return Event{}
	}
}

// The arm this delta added to handleEvent. Without it a typing notice fell
// through to the trace-level default and the panel never heard about it.
func TestHandleEventPushesATypingNotice(t *testing.T) {
	hub := NewHub()
	events, unsubscribe := hub.Subscribe()
	defer unsubscribe()

	bridge := typingBridge(hub, typingThread())
	bridge.handleEvent(&gmproto.TypingData{
		ConversationID: "conv-1",
		User:           &gmproto.User{Number: "+14125550188"},
		Type:           gmproto.TypingTypes_STARTED_TYPING,
	})

	evt := nextEvent(t, events)
	if evt.Event != "typing" {
		t.Fatalf("kind: got %q, want %q", evt.Event, "typing")
	}
	if evt.Typing == nil {
		t.Fatal("got no typing payload")
	}
	if evt.Typing.Sender != "Ada Lovelace" || !evt.Typing.Active {
		t.Errorf("got %+v, want Ada Lovelace typing", evt.Typing)
	}
}

// Nothing is pushed for a notice typingFrom drops, so the panel never starts
// its lapse timer for a thread it has no row for.
func TestHandleEventPushesNothingForAThreadItHasNotRead(t *testing.T) {
	hub := NewHub()
	events, unsubscribe := hub.Subscribe()
	defer unsubscribe()

	bridge := typingBridge(hub)
	bridge.handleEvent(&gmproto.TypingData{
		ConversationID: "conv-9",
		User:           &gmproto.User{Number: "+14125550188"},
		Type:           gmproto.TypingTypes_STARTED_TYPING,
	})

	select {
	case evt := <-events:
		t.Errorf("got %+v, want nothing pushed", evt)
	case <-time.After(50 * time.Millisecond):
	}
}

// cachedConversation must not reach for the network: handleEvent runs on
// libgm's own goroutine, and this Bridge has no client to reach with.
func TestCachedConversationAnswersFromTheCacheAlone(t *testing.T) {
	bridge := typingBridge(NewHub(), typingThread())

	if got := bridge.cachedConversation("conv-1"); got.GetConversationID() != "conv-1" {
		t.Errorf("got %+v, want the cached thread", got)
	}
	if got := bridge.cachedConversation("conv-9"); got != nil {
		t.Errorf("got %+v, want nothing for a thread the cache does not hold", got)
	}
}
