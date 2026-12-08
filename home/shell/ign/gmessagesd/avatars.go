package main

import (
	"context"
	"crypto/sha256"
	"fmt"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"github.com/rs/zerolog"

	"go.mau.fi/mautrix-gmessages/pkg/libgm/gmproto"
)

// Contact photos for the thread list.
//
// Google serves a photo as a thumbnail blob over the same relay as every other
// read, so the daemon writes each one into the cache directory and the wire
// carries the file path. Base64 in the JSON would put a whole photo in every
// conversation line the list sends, and a path lets Qt's own image cache do the
// work.

// avatarBatch is how many subjects go into one thumbnail request.
const avatarBatch = 20

// avatarFetchTimeout bounds one thumbnail request, which relays through the
// phone like every other read.
const avatarFetchTimeout = 30 * time.Second

// geminiPhoneNumber has a photo without being a saved contact.
const geminiPhoneNumber = "+18339913448"

// groupFaces is how many people a group with no picture of its own is drawn
// as. Three photos are still distinguishable in a list row; a fourth is not.
const groupFaces = 3

// avatarSubject is whose photo a thread shows.
type avatarSubject struct {
	// Key identifies the subject to Google and keys the relay's photo: a
	// participant id for a person, the picture's URL for a group.
	// Example: "11|+15551234567", or
	// "https://lh3.googleusercontent.com/...".
	Key string
	// Name is the person, as the thread names them, "" for a group picture.
	// It is what the panel draws a monogram from. Example: "Ada Lovelace".
	Name string
	// Number is the person's dialable number, "" for a group. It is what a
	// vCard export is matched on. Example: "+15551234567".
	Number string
	// Group is set when Key is a group picture URL rather than a participant.
	Group bool
	// AskRelay is set for a subject Google might have a photo for. A bare
	// number it has never seen is not worth a round trip through the phone,
	// but the vCard export may still know the person.
	AskRelay bool
}

// avatarStore is the on-disk photo cache. Every method is safe to call from any
// goroutine.
type avatarStore struct {
	// dir is "" when the cache directory could not be created, which turns
	// storing into a no-op and leaves the panel with monograms.
	dir string
	log zerolog.Logger

	mu sync.RWMutex
	// paths maps a subject key to its cached file, or "" for a subject Google
	// has no photo for. Example:
	// {"11|+15551234567" => "/home/oh/.cache/gmessagesd/avatars/3f2a....jpg"}
	paths map[string]string
}

func newAvatarStore(log zerolog.Logger) *avatarStore {
	dir, err := avatarDir()
	if err != nil {
		log.Err(err).Msg("No avatar cache; the panel will show monograms")
	}
	return &avatarStore{dir: dir, log: log, paths: make(map[string]string)}
}

// Path is the cached photo for a subject, and whether the store has an answer
// for it at all. A subject known to have no photo answers ("", true).
func (s *avatarStore) Path(key string) (string, bool) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	path, known := s.paths[key]
	return path, known
}

// Store writes a photo and returns its path. Empty data records that the
// subject has none, so it is not asked for again.
func (s *avatarStore) Store(key string, data []byte) string {
	if len(data) == 0 || s.dir == "" {
		s.remember(key, "")
		return ""
	}
	path := filepath.Join(s.dir, avatarFileName(data))
	if err := writeFileOnce(path, data); err != nil {
		s.log.Err(err).Str("path", path).Msg("Failed to cache an avatar")
		s.remember(key, "")
		return ""
	}
	s.remember(key, path)
	return path
}

func (s *avatarStore) remember(key, path string) {
	s.mu.Lock()
	s.paths[key] = path
	s.mu.Unlock()
}

// avatarFileName names a photo after its own bytes, so a contact who changes
// their picture gets a new path rather than a stale one out of Qt's cache.
func avatarFileName(data []byte) string {
	digest := sha256.Sum256(data)
	return fmt.Sprintf("%x%s", digest[:8], imageExtension(data))
}

// imageExtension names the file after what the bytes actually are, so Qt picks
// the right image handler. Google serves JPEG today, and that is the fallback.
func imageExtension(data []byte) string {
	switch http.DetectContentType(data) {
	case "image/png":
		return ".png"
	case "image/gif":
		return ".gif"
	case "image/webp":
		return ".webp"
	default:
		return ".jpg"
	}
}

// writeFileOnce writes data unless a file of that size is already there. The
// write goes through a temporary file, so a reader never sees a half-written
// photo.
func writeFileOnce(path string, data []byte) error {
	if info, err := os.Stat(path); err == nil && info.Size() == int64(len(data)) {
		return nil
	}
	temp, err := os.CreateTemp(filepath.Dir(path), ".avatar-*")
	if err != nil {
		return fmt.Errorf("create temporary avatar file: %w", err)
	}
	defer os.Remove(temp.Name())
	if _, err = temp.Write(data); err != nil {
		temp.Close()
		return fmt.Errorf("write avatar: %w", err)
	}
	if err = temp.Close(); err != nil {
		return fmt.Errorf("close avatar: %w", err)
	}
	if err = os.Rename(temp.Name(), path); err != nil {
		return fmt.Errorf("install avatar: %w", err)
	}
	return nil
}

// subjectsOf is whose photos a thread shows: the group's own picture, the one
// other person in a one-to-one thread, or -- for a group Google has no picture
// for -- the first few people in it, which the panel draws as a pile.
//
// A subject is returned for every person, whether or not Google is worth asking
// about them, because the vCard export answers for the numbers the relay does
// not.
func subjectsOf(conv *gmproto.Conversation) []avatarSubject {
	if conv.GetIsGroupChat() {
		if url := conv.GetGroupAvatarURL(); url != "" {
			return []avatarSubject{{Key: url, Group: true, AskRelay: true}}
		}
		return subjectsFor(others(conv))
	}
	people := others(conv)
	if len(people) != 1 {
		return nil
	}
	return subjectsFor(people)
}

func subjectsFor(people []*gmproto.Participant) []avatarSubject {
	var subjects []avatarSubject
	for _, participant := range people {
		subjects = append(subjects, avatarSubject{
			Key:      participant.GetID().GetParticipantID(),
			Name:     participantDisplayName(participant),
			Number:   participant.GetID().GetNumber(),
			AskRelay: mightHavePhoto(participant),
		})
	}
	return subjects
}

// others is everyone in a thread but this account, one record per person.
//
// A thread can list the same number twice, and the visible record is the one
// carrying the name, so a duplicate would otherwise draw the same person twice
// and name them only once. A record with no number to match on is taken at its
// word, there being nothing to tell it apart by.
func others(conv *gmproto.Conversation) []*gmproto.Participant {
	var people []*gmproto.Participant
	at := make(map[string]int)
	for _, participant := range conv.GetParticipants() {
		if participant.GetIsMe() {
			continue
		}
		key := numberKey(participant.GetID().GetNumber())
		index, repeated := at[key]
		if repeated && key != "" {
			if participant.GetIsVisible() && !people[index].GetIsVisible() {
				people[index] = participant
			}
			continue
		}
		at[key] = len(people)
		people = append(people, participant)
	}
	return people
}

// mightHavePhoto keeps the daemon from asking Google about every unsaved number
// it has ever texted: a photo comes with a contact, and Gemini is the one
// number that has one without being one.
func mightHavePhoto(participant *gmproto.Participant) bool {
	if participant.GetContactID() != "" {
		return true
	}
	number := participant.GetID().GetNumber()
	return strings.HasSuffix(number, ".goog") || number == geminiPhoneNumber
}

// AvatarPath is the cached photo for a thread, "" when it has none yet. A
// group the panel draws as a pile of its people has no one photo, and answers
// "" whatever the cache holds for them.
func (b *Bridge) AvatarPath(conv *gmproto.Conversation) string {
	subjects := subjectsOf(conv)
	if len(subjects) != 1 {
		return ""
	}
	return b.subjectPath(subjects[0])
}

// AvatarPeople is who a group with no picture of its own is drawn as: a few of
// the people in it, the ones with a photo first, because a pile of monograms
// says less than a pile of faces. Nil for a thread with one picture to draw.
func (b *Bridge) AvatarPeople(conv *gmproto.Conversation) []AvatarPerson {
	subjects := subjectsOf(conv)
	if len(subjects) < 2 {
		return nil
	}
	var faces, monograms []AvatarPerson
	for _, subject := range subjects {
		person := AvatarPerson{Name: subject.Name, AvatarPath: b.subjectPath(subject)}
		if person.AvatarPath == "" {
			monograms = append(monograms, person)
		} else {
			faces = append(faces, person)
		}
	}
	people := append(faces, monograms...)
	return people[:min(len(people), groupFaces)]
}

// subjectPath is the cached photo for one subject, "" for one with none yet.
// The relay's photo wins over the vCard export's, being the one the phone
// shows.
func (b *Bridge) subjectPath(subject avatarSubject) string {
	if path, _ := b.avatars.Path(subject.Key); path != "" {
		return path
	}
	return b.avatars.PathForNumber(subject.Number)
}

// refreshAvatars fetches the photos for threads the cache has not seen, then
// republishes the threads that gained one so the panel repaints with it.
func (b *Bridge) refreshAvatars(ctx context.Context, convs []*gmproto.Conversation) {
	people, groups := b.unknownSubjects(convs)
	arrived := make(map[string]struct{})
	for _, batch := range batches(people, avatarBatch) {
		for _, key := range b.fetchPeopleAvatars(ctx, batch) {
			arrived[key] = struct{}{}
		}
	}
	for _, url := range groups {
		if key := b.fetchGroupAvatar(ctx, url); key != "" {
			arrived[key] = struct{}{}
		}
	}
	b.republishThreadsWithNewPhotos(convs, arrived)
}

func (b *Bridge) republishThreadsWithNewPhotos(convs []*gmproto.Conversation, arrived map[string]struct{}) {
	for _, conv := range convs {
		for _, subject := range subjectsOf(conv) {
			if _, isNew := arrived[subject.Key]; isNew {
				b.publishConversation(conv)
				break
			}
		}
	}
}

// unknownSubjects splits the threads' photo subjects the cache has no answer
// for into participant ids and group picture URLs, which are fetched by
// different calls.
func (b *Bridge) unknownSubjects(convs []*gmproto.Conversation) (people, groups []string) {
	seen := make(map[string]struct{})
	for _, conv := range convs {
		for _, subject := range subjectsOf(conv) {
			if !subject.AskRelay {
				continue
			}
			if _, known := b.avatars.Path(subject.Key); known {
				continue
			}
			if _, repeated := seen[subject.Key]; repeated {
				continue
			}
			seen[subject.Key] = struct{}{}
			if subject.Group {
				groups = append(groups, subject.Key)
			} else {
				people = append(people, subject.Key)
			}
		}
	}
	return people, groups
}

// fetchPeopleAvatars asks for one batch of contact photos and returns the
// participants whose photo landed. A request that fails leaves the whole batch
// unknown, so the next refresh asks again.
func (b *Bridge) fetchPeopleAvatars(ctx context.Context, participantIDs []string) []string {
	ctx, cancel := context.WithTimeout(ctx, avatarFetchTimeout)
	defer cancel()

	resp, err := b.client.GetParticipantThumbnail(ctx, participantIDs...)
	if err != nil {
		b.log.Debug().Err(err).Strs("participants", participantIDs).Msg("Failed to fetch contact photos")
		return nil
	}
	var arrived []string
	answered := make(map[string]struct{}, len(resp.GetThumbnail()))
	for _, thumbnail := range resp.GetThumbnail() {
		answered[thumbnail.GetIdentifier()] = struct{}{}
		if b.avatars.Store(thumbnail.GetIdentifier(), thumbnail.GetData().GetImageBuffer()) != "" {
			arrived = append(arrived, thumbnail.GetIdentifier())
		}
	}
	// Google answers only about the participants it has a photo for, so the
	// ones missing from the response are recorded as having none.
	for _, participantID := range participantIDs {
		if _, ok := answered[participantID]; !ok {
			b.avatars.Store(participantID, nil)
		}
	}
	return arrived
}

// fetchGroupAvatar returns the URL it cached a picture for, or "" for a group
// whose picture did not arrive.
func (b *Bridge) fetchGroupAvatar(ctx context.Context, url string) string {
	ctx, cancel := context.WithTimeout(ctx, avatarFetchTimeout)
	defer cancel()

	data, err := b.client.DownloadAvatar(ctx, url)
	if err != nil {
		b.log.Debug().Err(err).Str("url", url).Msg("Failed to download a group photo")
		return ""
	}
	if b.avatars.Store(url, data) == "" {
		return ""
	}
	return url
}

// batches cuts a list into runs of at most size, so neither one oversized
// request nor one oversized transaction has to be built by every caller.
func batches[T any](items []T, size int) [][]T {
	var out [][]T
	for start := 0; start < len(items); start += size {
		end := min(start+size, len(items))
		out = append(out, items[start:end])
	}
	return out
}
