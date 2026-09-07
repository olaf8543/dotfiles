package main

import "testing"

func TestHubDeliversToEverySubscriber(t *testing.T) {
	hub := NewHub()
	first, closeFirst := hub.Subscribe()
	second, closeSecond := hub.Subscribe()
	defer closeFirst()
	defer closeSecond()

	hub.Publish(Event{Event: "status"})
	for name, events := range map[string]<-chan Event{"first": first, "second": second} {
		select {
		case evt := <-events:
			if evt.Event != "status" {
				t.Errorf("%s: got %q", name, evt.Event)
			}
		default:
			t.Errorf("%s: no event delivered", name)
		}
	}
}

func TestHubDropsWhenSubscriberIsFull(t *testing.T) {
	hub := NewHub()
	_, unsubscribe := hub.Subscribe()
	defer unsubscribe()

	for range eventBuffer + 5 {
		hub.Publish(Event{Event: "message"})
	}
	if hub.DroppedCount() != 5 {
		t.Errorf("dropped %d, want 5", hub.DroppedCount())
	}
}

func TestHubUnsubscribeIsIdempotent(t *testing.T) {
	hub := NewHub()
	_, unsubscribe := hub.Subscribe()
	unsubscribe()
	unsubscribe()
	hub.Publish(Event{Event: "status"})
}
