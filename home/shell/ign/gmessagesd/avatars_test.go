package main

import (
	"fmt"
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

// jpegHeader is the start of a JPEG, which is all content sniffing reads.
var jpegHeader = []byte{0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 'J', 'F', 'I', 'F', 0x00}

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

// onlySubject is the one subject a thread has, for the threads that have one.
func onlySubject(t *testing.T, conv *gmproto.Conversation) avatarSubject {
	t.Helper()
	subjects := subjectsOf(conv)
	if len(subjects) != 1 {
		t.Fatalf("got %d subjects, want 1", len(subjects))
	}
	return subjects[0]
}

func TestSubjectsOfOneOnOneThread(t *testing.T) {
	subject := onlySubject(t, &gmproto.Conversation{
		Participants: []*gmproto.Participant{
			{IsMe: true, ID: &gmproto.SmallInfo{ParticipantID: "me"}},
			{ContactID: "c-1", ID: &gmproto.SmallInfo{ParticipantID: "11|+15550100"}},
		},
	})
	if subject.Key != "11|+15550100" || subject.Group || !subject.AskRelay {
		t.Errorf("got %+v", subject)
	}
}

func TestSubjectsOfUnsavedNumberIsNotAskedOfTheRelay(t *testing.T) {
	subject := onlySubject(t, &gmproto.Conversation{
		Participants: []*gmproto.Participant{
			{IsMe: true},
			{ID: &gmproto.SmallInfo{ParticipantID: "11|+14125550100", Number: "+14125550100"}},
		},
	})
	if subject.AskRelay {
		t.Error("a number with no contact has no photo to ask Google for")
	}
	if subject.Number != "+14125550100" {
		t.Errorf("number: got %q", subject.Number)
	}
}

func TestSubjectsOfGroupUsesPictureURL(t *testing.T) {
	subject := onlySubject(t, &gmproto.Conversation{
		IsGroupChat:    true,
		GroupAvatarURL: "https://example.invalid/group.jpg",
	})
	if !subject.Group || subject.Key != "https://example.invalid/group.jpg" {
		t.Errorf("got %+v", subject)
	}
}

func TestSubjectsOfGroupWithoutPictureAreItsPeople(t *testing.T) {
	subjects := subjectsOf(groupOf("Ada", "Grace", "Edsger", "Alan"))
	if len(subjects) != 4 {
		t.Fatalf("got %d subjects, want one per person", len(subjects))
	}
	for index, want := range []string{"Ada", "Grace", "Edsger", "Alan"} {
		if subjects[index].Name != want {
			t.Errorf("subject %d: got %q, want %q", index, subjects[index].Name, want)
		}
		if subjects[index].Group {
			t.Errorf("subject %d is a person, not a group picture", index)
		}
	}
}

// The pile is capped, and a monogram in it says less than a face, so the people
// the cache has a photo for go in it first.
func TestAvatarPeopleTakesTheFacesFirst(t *testing.T) {
	store := newTestAvatarStore(t)
	store.Store("11|+15550104", []byte("a photo of Alan"))
	bridge := &Bridge{avatars: store}

	people := bridge.AvatarPeople(groupOf("Ada", "Grace", "Edsger", "Alan"))
	if len(people) != groupFaces {
		t.Fatalf("got %d faces, want %d", len(people), groupFaces)
	}
	if people[0].Name != "Alan" || people[0].AvatarPath == "" {
		t.Errorf("the one photo goes first: got %+v", people[0])
	}
	for _, person := range people[1:] {
		if person.AvatarPath != "" {
			t.Errorf("%q has no photo to draw: got %+v", person.Name, person)
		}
	}
}

func TestAvatarPeopleIsNothingForAThreadWithOnePicture(t *testing.T) {
	bridge := &Bridge{avatars: newTestAvatarStore(t)}
	if people := bridge.AvatarPeople(groupOf("Ada")); people != nil {
		t.Errorf("got %+v, want the one person's own photo instead", people)
	}
}

// groupOf is a group thread of these people, each a saved contact on their own
// number, plus this account.
func groupOf(names ...string) *gmproto.Conversation {
	conv := &gmproto.Conversation{
		IsGroupChat:  true,
		Participants: []*gmproto.Participant{{IsMe: true, ID: &gmproto.SmallInfo{ParticipantID: "me"}}},
	}
	for index, name := range names {
		number := fmt.Sprintf("+1555010%d", index+1)
		conv.Participants = append(conv.Participants, &gmproto.Participant{
			FullName:  name,
			ContactID: fmt.Sprintf("c-%d", index+1),
			IsVisible: true,
			ID:        &gmproto.SmallInfo{ParticipantID: "11|" + number, Number: number},
		})
	}
	return conv
}

// A thread listing the same number twice would otherwise draw that person
// twice, and name them only once.
func TestSubjectsOfGroupDropsARepeatedNumber(t *testing.T) {
	subjects := subjectsOf(&gmproto.Conversation{
		IsGroupChat: true,
		Participants: []*gmproto.Participant{
			{IsMe: true, ID: &gmproto.SmallInfo{ParticipantID: "me"}},
			{ID: &gmproto.SmallInfo{ParticipantID: "11|+15550101", Number: "+15550101"}},
			{FullName: "Ada", IsVisible: true, ID: &gmproto.SmallInfo{ParticipantID: "12|+15550101", Number: "+1 555 0101"}},
			{FullName: "Grace", IsVisible: true, ID: &gmproto.SmallInfo{ParticipantID: "11|+15550102", Number: "+15550102"}},
		},
	})
	if len(subjects) != 2 {
		t.Fatalf("got %d subjects, want 2", len(subjects))
	}
	if subjects[0].Name != "Ada" {
		t.Errorf("the visible record carries the name: got %q", subjects[0].Name)
	}
}

func TestSubjectsOfGroupWithNobodyInIt(t *testing.T) {
	if subjects := subjectsOf(&gmproto.Conversation{IsGroupChat: true}); subjects != nil {
		t.Errorf("got %+v, want nothing to draw", subjects)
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
