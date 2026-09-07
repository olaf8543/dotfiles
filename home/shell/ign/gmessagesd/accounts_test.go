package main

import (
	"errors"
	"testing"
)

func TestDescribeDevices(t *testing.T) {
	tests := []struct {
		name  string
		probe accountProbe
		want  string
	}{
		{"none", accountProbe{}, "no phone registered"},
		{"one", accountProbe{Devices: 1}, "1 phone registered"},
		{"several", accountProbe{Devices: 3}, "3 phones registered"},
		{"failed", accountProbe{Err: errors.New("boom")}, "could not be checked: boom"},
		// An error outranks a count, because a count read off a failed probe
		// would be a lie.
		{"failed with count", accountProbe{Devices: 2, Err: errors.New("boom")}, "could not be checked: boom"},
	}
	for _, test := range tests {
		t.Run(test.name, func(t *testing.T) {
			if got := describeDevices(test.probe); got != test.want {
				t.Errorf("got %q, want %q", got, test.want)
			}
		})
	}
}

func TestFirstPairableAccountPicksTheOneWithAPhone(t *testing.T) {
	probes := []accountProbe{
		{Index: 0, Email: "work@example.com"},
		{Index: 5, Email: "me@example.com", Devices: 1},
		{Index: 6, Email: "other@example.com", Devices: 2},
	}
	got := firstPairableAccount(probes)
	if got == nil || got.Index != 5 {
		t.Fatalf("got %+v, want the account at index 5", got)
	}
}

func TestFirstPairableAccountReturnsNilWhenNoneHaveAPhone(t *testing.T) {
	probes := []accountProbe{{Index: 0}, {Index: 1}}
	if got := firstPairableAccount(probes); got != nil {
		t.Errorf("got %+v, want nil", got)
	}
}

func TestPairingFlagsDefaultToTheFirstAccountAndTheBrowser(t *testing.T) {
	authUser, paste, err := pairingFlags("login", nil)
	if err != nil {
		t.Fatalf("pairingFlags: %v", err)
	}
	if authUser != 0 {
		t.Errorf("authuser: got %d, want 0", authUser)
	}
	if paste {
		t.Error("cookies must come from the browser unless --paste is given")
	}
}

func TestPairingFlagsReadTheIndex(t *testing.T) {
	authUser, _, err := pairingFlags("login", []string{"--authuser", "5"})
	if err != nil {
		t.Fatalf("pairingFlags: %v", err)
	}
	if authUser != 5 {
		t.Errorf("got %d, want 5", authUser)
	}
}

func TestPairingFlagsReadPaste(t *testing.T) {
	_, paste, err := pairingFlags("login", []string{"--paste"})
	if err != nil {
		t.Fatalf("pairingFlags: %v", err)
	}
	if !paste {
		t.Error("expected --paste to select the paste prompt")
	}
}

func TestPairingFlagsRejectANegativeIndex(t *testing.T) {
	if _, _, err := pairingFlags("login", []string{"--authuser", "-1"}); err == nil {
		t.Error("expected an error for a negative account index")
	}
}
