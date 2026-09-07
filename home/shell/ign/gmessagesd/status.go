package main

import (
	"sync"
)

// statusHolder is one account's health, and the hub it announces a change on.
//
// Both networks report the same four things and announce them the same way, so
// they share this rather than each keeping a mutex, four setters and the
// publish that goes with every one of them.
type statusHolder struct {
	hub *Hub

	mu     sync.RWMutex
	status Status
}

// newStatusHolder starts an account off as unpaired and disconnected, with the
// phone presumed to be answering -- the one of the four that is only ever
// learnt by being told otherwise.
func newStatusHolder(account string, hub *Hub) *statusHolder {
	return &statusHolder{
		hub:    hub,
		status: Status{Account: account, PhoneResponding: true},
	}
}

func (s *statusHolder) Status() Status {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.status
}

func (s *statusHolder) setPaired(paired bool) {
	s.change(func(status *Status) { status.Paired = paired })
}

func (s *statusHolder) setConnected(connected bool) {
	s.change(func(status *Status) { status.Connected = connected })
}

func (s *statusHolder) setPhoneResponding(responding bool) {
	s.change(func(status *Status) { status.PhoneResponding = responding })
}

func (s *statusHolder) setStatusError(message string) {
	s.change(func(status *Status) { status.Error = message })
}

// clearStatusError says nothing when there was nothing wrong, so a run of
// successful reads does not push a status event each time.
func (s *statusHolder) clearStatusError() {
	s.mu.Lock()
	hadError := s.status.Error != ""
	s.status.Error = ""
	status := s.status
	s.mu.Unlock()
	if hadError {
		s.hub.Publish(Event{Event: "status", Status: &status})
	}
}

// change applies one edit and announces the result.
func (s *statusHolder) change(edit func(*Status)) {
	s.mu.Lock()
	edit(&s.status)
	status := s.status
	s.mu.Unlock()
	s.hub.Publish(Event{Event: "status", Status: &status})
}
