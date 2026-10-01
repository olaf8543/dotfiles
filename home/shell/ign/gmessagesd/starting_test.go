package main

import (
	"context"
	"errors"
	"testing"
	"time"
)

// countingBackend counts what reached the network, for telling a command that
// waited for the connection from one that went ahead.
type countingBackend struct {
	fakeBackend
	refreshes int
	reads     int
}

func (c *countingBackend) RefreshConversations(ctx context.Context, count int) ([]Conversation, error) {
	c.refreshes++
	return nil, nil
}

func (c *countingBackend) Messages(ctx context.Context, conversationID string, count int, before *Cursor, cached bool) (MessagePage, error) {
	c.reads++
	return MessagePage{}, nil
}

// The store answers a starting daemon at once, so a freshly restarted panel
// draws its inbox and threads without waiting on Google.
func TestStartingAccountAnswersFromTheStoreAtOnce(t *testing.T) {
	inner := &countingBackend{fakeBackend: fakeBackend{conversations: []Conversation{{ID: "c1"}}}}
	account := startingUp{backend: inner, connected: make(chan struct{})}
	ctx, cancel := context.WithTimeout(context.Background(), time.Second)
	defer cancel()

	if got := account.Conversations(10); len(got) != 1 {
		t.Errorf("conversations: got %v", got)
	}
	if _, err := account.Messages(ctx, "c1", 10, nil, true); err != nil || inner.reads != 1 {
		t.Errorf("cached read: err %v, reads %d", err, inner.reads)
	}
}

// What has to go to Google waits for the connection, rather than going out
// on a client that is not listening for the answer yet.
func TestStartingAccountHoldsNetworkCommandsUntilConnected(t *testing.T) {
	inner := &countingBackend{}
	connected := make(chan struct{})
	account := startingUp{backend: inner, connected: connected}

	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Millisecond)
	defer cancel()
	if _, err := account.RefreshConversations(ctx, 10); !errors.Is(err, context.DeadlineExceeded) || inner.refreshes != 0 {
		t.Fatalf("refresh before connecting: err %v, refreshes %d", err, inner.refreshes)
	}

	close(connected)
	if _, err := account.RefreshConversations(context.Background(), 10); err != nil || inner.refreshes != 1 {
		t.Errorf("refresh once connected: err %v, refreshes %d", err, inner.refreshes)
	}
	if _, err := account.Messages(context.Background(), "c1", 10, nil, false); err != nil || inner.reads != 1 {
		t.Errorf("Google read once connected: err %v, reads %d", err, inner.reads)
	}
}
