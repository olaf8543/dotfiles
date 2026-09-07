package main

import "sync"

// eventBuffer is how many pushes a slow front end may fall behind before its
// oldest events start being dropped.
const eventBuffer = 64

// Hub fans one event out to every connected front end.
type Hub struct {
	mu          sync.Mutex
	subscribers map[chan Event]struct{}
	dropped     int
}

func NewHub() *Hub {
	return &Hub{subscribers: make(map[chan Event]struct{})}
}

// Subscribe returns a channel of pushed events and the function that closes it.
// The unsubscribe function is idempotent.
func (h *Hub) Subscribe() (<-chan Event, func()) {
	events := make(chan Event, eventBuffer)
	h.mu.Lock()
	h.subscribers[events] = struct{}{}
	h.mu.Unlock()

	var once sync.Once
	unsubscribe := func() {
		once.Do(func() {
			h.mu.Lock()
			delete(h.subscribers, events)
			h.mu.Unlock()
			close(events)
		})
	}
	return events, unsubscribe
}

// Publish never blocks: it is called from libgm's own goroutines, where a stuck
// send would stall the long poll for every other subscriber too. A subscriber
// whose buffer is full loses the event rather than holding everyone up; the
// front end re-reads state on reconnect, so a dropped push is recoverable.
func (h *Hub) Publish(evt Event) {
	h.mu.Lock()
	defer h.mu.Unlock()
	for subscriber := range h.subscribers {
		select {
		case subscriber <- evt:
		default:
			h.dropped++
		}
	}
}

// DroppedCount is how many pushes have been discarded for full buffers.
func (h *Hub) DroppedCount() int {
	h.mu.Lock()
	defer h.mu.Unlock()
	return h.dropped
}
