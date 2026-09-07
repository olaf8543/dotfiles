package main

import (
	"os"
	"path/filepath"
	"testing"

	"github.com/rs/zerolog"

	"go.mau.fi/mautrix-gmessages/pkg/libgm/gmproto"
)

// pngPixel is a one-pixel PNG, i.e. the smallest thing content sniffing can
// call an image.
var pngPixel = []byte{
	0x89, 'P', 'N', 'G', 0x0d, 0x0a, 0x1a, 0x0a,
	0x00, 0x00, 0x00, 0x0d, 'I', 'H', 'D', 'R',
	0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
	0x08, 0x06, 0x00, 0x00, 0x00, 0x1f, 0x15, 0xc4,
	0x89,
}

func newTestAvatarStore(t *testing.T) *avatarStore {
	t.Helper()
	return &avatarStore{
		dir:   t.TempDir(),
		log:   zerolog.Nop(),
		paths: make(map[string]string),
	}
}

func TestAvatarStoreWritesAndRemembers(t *testing.T) {
	store := newTestAvatarStore(t)

	if _, known := store.Path("11|+15550100"); known {
		t.Error("an unseen subject must not be known")
	}

	path := store.Store("11|+15550100", pngPixel)
	if filepath.Ext(path) != ".png" {
		t.Errorf("extension: got %q, want .png", filepath.Ext(path))
	}
	written, err := os.ReadFile(path)
	if err != nil {
		t.Fatalf("read back: %v", err)
	}
	if len(written) != len(pngPixel) {
		t.Errorf("size: got %d, want %d", len(written), len(pngPixel))
	}

	got, known := store.Path("11|+15550100")
	if !known || got != path {
		t.Errorf("lookup: got (%q, %v), want (%q, true)", got, known, path)
	}
}

func TestAvatarStoreRemembersMissingPhoto(t *testing.T) {
	store := newTestAvatarStore(t)

	if path := store.Store("11|+15550100", nil); path != "" {
		t.Errorf("got %q, want no path", path)
	}
	path, known := store.Path("11|+15550100")
	if !known || path != "" {
		t.Errorf("got (%q, %v), want (\"\", true)", path, known)
	}
}

func TestAvatarStoreWithoutCacheDirectory(t *testing.T) {
	store := &avatarStore{log: zerolog.Nop(), paths: make(map[string]string)}

	if path := store.Store("11|+15550100", pngPixel); path != "" {
		t.Errorf("got %q, want no path", path)
	}
}

func TestImageExtensionFallsBackToJPEG(t *testing.T) {
	if got := imageExtension([]byte("not an image")); got != ".jpg" {
		t.Errorf("got %q, want .jpg", got)
	}
}

func TestSubjectOfOneOnOneThread(t *testing.T) {
	subject, ok := subjectOf(&gmproto.Conversation{
		Participants: []*gmproto.Participant{
			{IsMe: true, ID: &gmproto.SmallInfo{ParticipantID: "me"}},
			{ContactID: "c-1", ID: &gmproto.SmallInfo{ParticipantID: "11|+15550100"}},
		},
	})
	if !ok {
		t.Fatal("expected a subject")
	}
	if subject.Key != "11|+15550100" || subject.Group || !subject.AskRelay {
		t.Errorf("got %+v", subject)
	}
}

func TestSubjectOfUnsavedNumberIsNotAskedOfTheRelay(t *testing.T) {
	subject, ok := subjectOf(&gmproto.Conversation{
		Participants: []*gmproto.Participant{
			{IsMe: true},
			{ID: &gmproto.SmallInfo{ParticipantID: "11|+14125550100", Number: "+14125550100"}},
		},
	})
	if !ok {
		t.Fatal("the vCard export may still know the number")
	}
	if subject.AskRelay {
		t.Error("a number with no contact has no photo to ask Google for")
	}
	if subject.Number != "+14125550100" {
		t.Errorf("number: got %q", subject.Number)
	}
}

func TestSubjectOfGroupUsesPictureURL(t *testing.T) {
	subject, ok := subjectOf(&gmproto.Conversation{
		IsGroupChat:    true,
		GroupAvatarURL: "https://example.invalid/group.jpg",
	})
	if !ok {
		t.Fatal("expected a subject")
	}
	if !subject.Group || subject.Key != "https://example.invalid/group.jpg" {
		t.Errorf("got %+v", subject)
	}
}

func TestSubjectOfGroupWithoutPicture(t *testing.T) {
	if _, ok := subjectOf(&gmproto.Conversation{IsGroupChat: true}); ok {
		t.Error("a group with no picture has no photo to ask for")
	}
}

func TestBatchesCutsToSize(t *testing.T) {
	got := batches([]string{"a", "b", "c", "d", "e"}, 2)
	want := [][]string{{"a", "b"}, {"c", "d"}, {"e"}}
	if len(got) != len(want) {
		t.Fatalf("got %d batches, want %d", len(got), len(want))
	}
	for i := range want {
		if len(got[i]) != len(want[i]) {
			t.Errorf("batch %d: got %v, want %v", i, got[i], want[i])
		}
	}
}

func TestBatchesOfNothing(t *testing.T) {
	if got := batches[string](nil, 4); got != nil {
		t.Errorf("got %v, want nil", got)
	}
}
