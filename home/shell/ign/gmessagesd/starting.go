package main

import "context"

// startingUp is an account whose connection to the network is still being
// made. The daemon serves the panel while it connects, because a connect is
// at least a round trip to Google and often a heal on top, and the shell
// restarts the daemon with every reload.
//
// What the store holds is answered at once: the status, the thread list and a
// thread's cached page. Every command that has to reach the network waits
// until the connection attempt has ended, either way, or until its own
// deadline. Sent sooner, it would go out on a client that is not yet
// listening for the answer.
type startingUp struct {
	backend
	// connected is closed once the connection attempt has ended.
	connected <-chan struct{}
}

func (s startingUp) untilConnected(ctx context.Context) error {
	select {
	case <-s.connected:
		return nil
	case <-ctx.Done():
		return ctx.Err()
	}
}

func (s startingUp) RefreshConversations(ctx context.Context, count int) ([]Conversation, error) {
	if err := s.untilConnected(ctx); err != nil {
		return nil, err
	}
	return s.backend.RefreshConversations(ctx, count)
}

func (s startingUp) Messages(ctx context.Context, conversationID string, count int, before *Cursor, cached bool) (MessagePage, error) {
	if !cached {
		if err := s.untilConnected(ctx); err != nil {
			return MessagePage{}, err
		}
	}
	return s.backend.Messages(ctx, conversationID, count, before, cached)
}

func (s startingUp) Send(ctx context.Context, message Outgoing) (string, error) {
	if err := s.untilConnected(ctx); err != nil {
		return "", err
	}
	return s.backend.Send(ctx, message)
}

func (s startingUp) React(ctx context.Context, conversationID, messageID, emoji string, remove bool) error {
	if err := s.untilConnected(ctx); err != nil {
		return err
	}
	return s.backend.React(ctx, conversationID, messageID, emoji, remove)
}

func (s startingUp) DeleteMessage(ctx context.Context, messageID string) error {
	if err := s.untilConnected(ctx); err != nil {
		return err
	}
	return s.backend.DeleteMessage(ctx, messageID)
}

func (s startingUp) FetchMedia(ctx context.Context, conversationID, messageID string, index int) (Media, error) {
	if err := s.untilConnected(ctx); err != nil {
		return Media{}, err
	}
	return s.backend.FetchMedia(ctx, conversationID, messageID, index)
}

func (s startingUp) MarkRead(ctx context.Context, conversationID, messageID string) error {
	if err := s.untilConnected(ctx); err != nil {
		return err
	}
	return s.backend.MarkRead(ctx, conversationID, messageID)
}

func (s startingUp) Reauth(ctx context.Context) error {
	if err := s.untilConnected(ctx); err != nil {
		return err
	}
	return s.backend.Reauth(ctx)
}
