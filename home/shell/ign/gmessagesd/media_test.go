package main

import (
	"bytes"
	"context"
	"errors"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"sync"
	"testing"
	"time"

	"github.com/rs/zerolog"
	"google.golang.org/protobuf/proto"

	"go.mau.fi/mautrix-gmessages/pkg/libgm/gmproto"
)

func newTestMediaStore(t *testing.T) *mediaStore {
	t.Helper()
	return &mediaStore{dir: t.TempDir(), log: zerolog.Nop()}
}

func TestMediaStoreWritesTheFile(t *testing.T) {
	store := newTestMediaStore(t)

	path := store.Store(Media{Name: "IMG_0042.JPG", Mime: "image/jpeg"}, pngPixel)
	if filepath.Ext(path) != ".jpg" {
		t.Errorf("extension: got %q, want .jpg from the content type", filepath.Ext(path))
	}
	written, err := os.ReadFile(path)
	if err != nil {
		t.Fatalf("read back: %v", err)
	}
	if len(written) != len(pngPixel) {
		t.Errorf("size: got %d, want %d", len(written), len(pngPixel))
	}
}

func TestMediaStoreNamesTheFileAfterItsBytes(t *testing.T) {
	store := newTestMediaStore(t)

	first := store.Store(Media{Mime: "image/png"}, pngPixel)
	second := store.Store(Media{Mime: "image/png"}, pngPixel)
	if first != second {
		t.Errorf("the same bytes belong in one file: got %q and %q", first, second)
	}

	changed := store.Store(Media{Mime: "image/png"}, append([]byte{}, append(pngPixel, 0x00)...))
	if changed == first {
		t.Error("different bytes must not share a file, or Qt serves the stale one")
	}
}

func TestMediaStoreWithoutCacheDirectory(t *testing.T) {
	store := &mediaStore{log: zerolog.Nop()}

	if path := store.Store(Media{}, pngPixel); path != "" {
		t.Errorf("got %q, want no path", path)
	}
}

// One case per state, in the order attachmentState asks.
func TestAttachmentStates(t *testing.T) {
	dir := t.TempDir()
	present := filepath.Join(dir, "present.jpg")
	if err := os.WriteFile(present, pngPixel, 0o644); err != nil {
		t.Fatal(err)
	}
	gone := filepath.Join(dir, "gone.jpg")
	full := attachment{MediaID: "media-1", DecryptionKey: []byte{1}}
	thumbnailOnly := attachment{ThumbnailID: "thumb-1", ThumbnailKey: []byte{1}}

	cases := []struct {
		name     string
		row      attachment
		failed   bool
		want     string
		wantPath string
	}{
		{name: "ready", row: attachment{Path: present, DownloadedAt: 1}, want: "ready", wantPath: present},
		{name: "thumbnail", row: attachment{ThumbnailPath: present, MediaID: "media-1"}, want: "thumbnail", wantPath: present},
		{name: "a missing full file falls back to the thumbnail", row: attachment{Path: gone, ThumbnailPath: present, DownloadedAt: 1}, want: "thumbnail", wantPath: present},
		{name: "not downloaded", row: attachment{Path: gone, DownloadedAt: 1, MediaID: "media-1", DecryptionKey: []byte{1}}, want: "notDownloaded"},
		{name: "waiting", row: attachment{}, want: "waiting"},
		{name: "an id without its key is still waiting", row: attachment{MediaID: "media-1"}, want: "waiting"},
		{name: "failed", row: full, failed: true, want: "failed"},
		{name: "pending", row: full, want: "pending"},
		{name: "pending on a thumbnail id alone", row: thumbnailOnly, want: "pending"},
	}
	for _, test := range cases {
		state, path, _ := attachmentState(test.row, test.failed)
		if state != test.want || path != test.wantPath {
			t.Errorf("%s: got (%q, %q), want (%q, %q)", test.name, state, path, test.want, test.wantPath)
		}
	}
}

func TestWantedUnpromptedOnlyCoversSmallImagesNotYetFetched(t *testing.T) {
	cases := []struct {
		media Media
		want  bool
	}{
		{media: Media{Kind: "image", Size: 1024, State: "pending"}, want: true},
		{media: Media{Kind: "image", Size: 1024, State: "thumbnail", ID: "media-1"}, want: true},
		{media: Media{Kind: "image", Size: 1024, State: "thumbnail"}, want: false},
		{media: Media{Kind: "image", Size: 1024, State: "notDownloaded"}, want: false},
		{media: Media{Kind: "image", Size: 1024, State: "ready"}, want: false},
		{media: Media{Kind: "image", Size: 1024, State: "waiting"}, want: false},
		{media: Media{Kind: "image", Size: maxAutoDownloadBytes + 1, State: "pending"}, want: false},
		{media: Media{Kind: "video", Size: 1024, State: "pending"}, want: false},
		{media: Media{Kind: "file", Size: 1024, State: "pending"}, want: false},
	}
	for _, test := range cases {
		if got := wantedUnprompted(test.media); got != test.want {
			t.Errorf("%+v: got %v, want %v", test.media, got, test.want)
		}
	}
}

// fakeDownloader stands in for libgm. It answers each media id with the bytes
// in files, and records what it was asked.
type fakeDownloader struct {
	mu    sync.Mutex
	files map[string][]byte
	// gate, when set, holds every download until it is closed.
	gate      chan struct{}
	downloads map[string]int
	// fullSize receives "<message> <part>" for every full-size request.
	fullSize chan string
}

func newFakeDownloader(files map[string][]byte) *fakeDownloader {
	return &fakeDownloader{files: files, downloads: map[string]int{}, fullSize: make(chan string, 8)}
}

func (f *fakeDownloader) DownloadMedia(_ context.Context, mediaID string, decryptionKey []byte) (io.ReadCloser, error) {
	if f.gate != nil {
		<-f.gate
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	f.downloads[mediaID]++
	data, ok := f.files[mediaID]
	if !ok {
		return nil, errors.New("failed to decrypt media")
	}
	return io.NopCloser(bytes.NewReader(data)), nil
}

func (f *fakeDownloader) GetFullSizeImage(ctx context.Context, messageID, actionMessageID string) (*gmproto.GetFullSizeImageResponse, error) {
	f.fullSize <- messageID + " " + actionMessageID
	return &gmproto.GetFullSizeImageResponse{}, nil
}

func (f *fakeDownloader) count(mediaID string) int {
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.downloads[mediaID]
}

func newMediaBridge(t *testing.T, downloads *fakeDownloader) *Bridge {
	t.Helper()
	hub := NewHub()
	return &Bridge{
		log: zerolog.Nop(), hub: hub, store: newTestStore(t), media: newTestMediaStore(t),
		statusHolder: newStatusHolder(accountGoogle, hub), downloads: downloads,
		downloading:     map[attachmentKey]chan struct{}{},
		failedDownloads: map[attachmentKey]struct{}{},
		fullSizeAsked:   map[attachmentKey]struct{}{},
	}
}

// photoMessage is a message carrying one photo, with whatever ids Google sent.
func photoMessage(content *gmproto.MediaContent) *gmproto.Message {
	content.MimeType = "image/png"
	content.MediaName = "photo.png"
	content.Size = int64(len(pngPixel))
	return &gmproto.Message{
		MessageID:      "m1",
		ConversationID: "c1",
		MessageInfo: []*gmproto.MessageInfo{
			{ActionMessageID: proto.String("part-1"), Data: &gmproto.MessageInfo_MediaContent{MediaContent: content}},
		},
	}
}

// receive is what a thread read does with a message: store its attachments,
// describe it, store it.
func receive(b *Bridge, msg *gmproto.Message) Message {
	b.rememberAttachments([]*gmproto.Message{msg})
	described := []Message{b.convertMessage(msg)}
	b.withAttachmentFiles(described)
	b.rememberMessages(described)
	return described[0]
}

func TestFetchMediaDownloadsAndRemembersAcrossARestart(t *testing.T) {
	downloads := newFakeDownloader(map[string][]byte{"media-1": pngPixel})
	bridge := newMediaBridge(t, downloads)
	received := receive(bridge, photoMessage(&gmproto.MediaContent{MediaID: "media-1", DecryptionKey: []byte{1}}))
	if received.Media[0].State != "pending" {
		t.Fatalf("before the download: got %q, want pending", received.Media[0].State)
	}

	media, err := bridge.FetchMedia(context.Background(), "c1", "m1", 0)
	if err != nil {
		t.Fatalf("fetch: %v", err)
	}
	if media.State != "ready" || !fileExists(media.Path) {
		t.Fatalf("got %+v, want a file on disk", media)
	}

	// A restart is a bridge with nothing in memory and the same store.
	restarted := newMediaBridge(t, downloads)
	restarted.store, restarted.media = bridge.store, bridge.media
	again := receive(restarted, photoMessage(&gmproto.MediaContent{MediaID: "media-1", DecryptionKey: []byte{1}}))
	if again.Media[0].State != "ready" || again.Media[0].Path != media.Path {
		t.Errorf("after a restart: got %+v, want the same file", again.Media[0])
	}
	if downloads.count("media-1") != 1 {
		t.Errorf("downloaded %d times, want once", downloads.count("media-1"))
	}
}

// Google sends a photo with only a thumbnail id, and the full id later, as an
// update to the same message.
func TestAThumbnailIsReplacedByTheFullImage(t *testing.T) {
	full := append(append([]byte{}, pngPixel...), 0x01)
	downloads := newFakeDownloader(map[string][]byte{"thumb-1": pngPixel, "media-1": full})
	bridge := newMediaBridge(t, downloads)
	receive(bridge, photoMessage(&gmproto.MediaContent{ThumbnailMediaID: "thumb-1", ThumbnailDecryptionKey: []byte{1}}))

	media, err := bridge.FetchMedia(context.Background(), "c1", "m1", 0)
	if err != nil {
		t.Fatalf("fetch the thumbnail: %v", err)
	}
	if media.State != "thumbnail" || !fileExists(media.Path) {
		t.Fatalf("got %+v, want the thumbnail drawn", media)
	}
	select {
	case asked := <-downloads.fullSize:
		if asked != "m1 part-1" {
			t.Errorf("full size asked for %q, want m1 part-1", asked)
		}
	case <-time.After(5 * time.Second):
		t.Fatal("the full size was never asked for")
	}

	update := receive(bridge, photoMessage(&gmproto.MediaContent{
		MediaID: "media-1", DecryptionKey: []byte{2},
		ThumbnailMediaID: "thumb-1", ThumbnailDecryptionKey: []byte{1},
	}))
	if !wantedUnprompted(update.Media[0]) {
		t.Fatalf("the update is not fetched unasked: %+v", update.Media[0])
	}
	media, err = bridge.FetchMedia(context.Background(), "c1", "m1", 0)
	if err != nil {
		t.Fatalf("fetch the full image: %v", err)
	}
	if media.State != "ready" || media.Path == "" {
		t.Errorf("got %+v, want the full image", media)
	}
	if data, _ := os.ReadFile(media.Path); len(data) != len(full) {
		t.Errorf("drawn file has %d bytes, want the full image's %d", len(data), len(full))
	}
}

func TestAClearedFileIsNotDownloadedUntilAsked(t *testing.T) {
	downloads := newFakeDownloader(map[string][]byte{"media-1": pngPixel})
	bridge := newMediaBridge(t, downloads)
	message := photoMessage(&gmproto.MediaContent{MediaID: "media-1", DecryptionKey: []byte{1}})
	receive(bridge, message)
	media, err := bridge.FetchMedia(context.Background(), "c1", "m1", 0)
	if err != nil {
		t.Fatalf("fetch: %v", err)
	}
	if err = os.Remove(media.Path); err != nil {
		t.Fatal(err)
	}

	cleared := receive(bridge, message)
	if cleared.Media[0].State != "notDownloaded" {
		t.Fatalf("got %q, want notDownloaded", cleared.Media[0].State)
	}
	if wantedUnprompted(cleared.Media[0]) {
		t.Error("a file the user cleared must not be fetched again unasked")
	}

	media, err = bridge.FetchMedia(context.Background(), "c1", "m1", 0)
	if err != nil || media.State != "ready" {
		t.Errorf("asked for: got (%+v, %v), want it downloaded again", media, err)
	}
}

func TestAnAttachmentGoogleHasNotSentIsWaiting(t *testing.T) {
	bridge := newMediaBridge(t, newFakeDownloader(nil))
	received := receive(bridge, photoMessage(&gmproto.MediaContent{}))
	if received.Media[0].State != "waiting" {
		t.Fatalf("got %q, want waiting", received.Media[0].State)
	}
	if _, err := bridge.FetchMedia(context.Background(), "c1", "m1", 0); !errors.Is(err, errNotSentYet) {
		t.Errorf("got %v, want errNotSentYet", err)
	}
}

func TestInlineBytesAreWrittenOnArrival(t *testing.T) {
	bridge := newMediaBridge(t, newFakeDownloader(nil))
	received := receive(bridge, photoMessage(&gmproto.MediaContent{MediaData: pngPixel}))
	if received.Media[0].State != "ready" || !fileExists(received.Media[0].Path) {
		t.Errorf("got %+v, want the inline bytes on disk", received.Media[0])
	}
}

// Beside a thumbnail id, the bytes a message carries are a preview a few dozen
// pixels across, not the photo. They must not stand in for the file, or the
// bubble draws them blown up and nothing ever fetches the real image.
func TestAnInlinePreviewBesideAThumbnailIdIsNotTheFile(t *testing.T) {
	downloads := newFakeDownloader(map[string][]byte{"thumb-1": pngPixel})
	bridge := newMediaBridge(t, downloads)
	received := receive(bridge, photoMessage(&gmproto.MediaContent{
		ThumbnailMediaID: "thumb-1", ThumbnailDecryptionKey: []byte{1}, MediaData: jpegHeader,
	}))
	if received.Media[0].State != "pending" || received.Media[0].Path != "" {
		t.Fatalf("got %+v, want pending with no file", received.Media[0])
	}

	media, err := bridge.FetchMedia(context.Background(), "c1", "m1", 0)
	if err != nil {
		t.Fatalf("fetch: %v", err)
	}
	if media.State != "thumbnail" || downloads.count("thumb-1") != 1 {
		t.Errorf("got %+v after %d thumbnail downloads, want Google's thumbnail", media, downloads.count("thumb-1"))
	}
	select {
	case <-downloads.fullSize:
	case <-time.After(5 * time.Second):
		t.Fatal("the full size was never asked for")
	}
}

func TestAFailedDownloadIsReportedAndPublished(t *testing.T) {
	bridge := newMediaBridge(t, newFakeDownloader(nil))
	events, unsubscribe := bridge.hub.Subscribe()
	defer unsubscribe()
	receive(bridge, photoMessage(&gmproto.MediaContent{MediaID: "media-1", DecryptionKey: []byte{1}}))

	media, err := bridge.FetchMedia(context.Background(), "c1", "m1", 0)
	if err == nil || media.State != "failed" {
		t.Fatalf("got (%+v, %v), want a failure", media, err)
	}
	evt := <-events
	if evt.Event != "media" || evt.MessageID != "m1" || evt.Index == nil || *evt.Index != 0 || evt.Attachment.State != "failed" {
		t.Errorf("got %+v, want a media event for the failure", evt)
	}
}

// Every thread read starts its images downloading, so two reads close together
// ask for the same attachment twice.
func TestFetchMediaDownloadsAnAttachmentOnceAtATime(t *testing.T) {
	downloads := newFakeDownloader(map[string][]byte{"media-1": pngPixel})
	downloads.gate = make(chan struct{})
	bridge := newMediaBridge(t, downloads)
	receive(bridge, photoMessage(&gmproto.MediaContent{MediaID: "media-1", DecryptionKey: []byte{1}}))

	var done sync.WaitGroup
	for range 3 {
		done.Go(func() {
			if media, err := bridge.FetchMedia(context.Background(), "c1", "m1", 0); err != nil || media.State != "ready" {
				t.Errorf("got (%+v, %v)", media, err)
			}
		})
	}
	time.Sleep(50 * time.Millisecond)
	close(downloads.gate)
	done.Wait()
	if downloads.count("media-1") != 1 {
		t.Errorf("downloaded %d times, want once", downloads.count("media-1"))
	}
}

// Qt cannot decode HEIC, so the panel draws a JPEG made beside it and opens
// the original.
func TestAHEICImageIsDrawnAsJPEG(t *testing.T) {
	if _, err := exec.LookPath("heif-convert"); err != nil {
		t.Skip("no heif-convert")
	}
	if _, err := exec.LookPath("magick"); err != nil {
		t.Skip("no magick to make a HEIC with")
	}
	source := filepath.Join(t.TempDir(), "source.heic")
	if output, err := exec.Command("magick", "-size", "16x16", "xc:red", source).CombinedOutput(); err != nil {
		t.Skipf("magick cannot write HEIC here: %v: %s", err, output)
	}
	heic, err := os.ReadFile(source)
	if err != nil {
		t.Fatal(err)
	}

	store := newTestMediaStore(t)
	path, original := store.StoreDrawable(Media{Mime: "image/heic"}, heic)
	if filepath.Ext(path) != ".jpg" || !fileExists(path) {
		t.Errorf("drawn: got %q, want a JPEG on disk", path)
	}
	if filepath.Ext(original) != ".heic" || !fileExists(original) {
		t.Errorf("original: got %q, want the HEIC kept", original)
	}
}

// An iPhone photo can be declared HEIC and still be JPEG bytes. Converting
// those fails every time, and the file is drawable as it is.
func TestJPEGBytesDeclaredHEICAreNotConverted(t *testing.T) {
	store := newTestMediaStore(t)

	path, original := store.StoreDrawable(Media{Name: "IMG_0042.HEIC", Mime: "image/heic"}, jpegHeader)
	if filepath.Ext(path) != ".jpg" || !fileExists(path) {
		t.Errorf("drawn: got %q, want the bytes kept as a .jpg", path)
	}
	if original != "" {
		t.Errorf("original: got %q, want none, since nothing was converted", original)
	}
}

func TestMediaExtensionSources(t *testing.T) {
	cases := []struct {
		name  string
		media Media
		data  []byte
		want  string
	}{
		{name: "from the file name", media: Media{Name: "clip.MP4", Mime: "video/mp4"}, want: ".mp4"},
		{name: "from the content type", media: Media{Name: "clip", Mime: "video/mp4"}, want: ".mp4"},
		{name: "a dot that is not an extension", media: Media{Name: "photo.2026-09-04", Mime: "image/png"}, want: ".png"},
		{name: "sniffed", media: Media{}, data: pngPixel, want: ".png"},
		{name: "sniffed as text", media: Media{}, data: []byte("just a note"), want: ".txt"},
		{name: "unknown", media: Media{}, data: []byte{0x00, 0x01, 0x02, 0x03}, want: ".bin"},
	}
	for _, test := range cases {
		if got := mediaExtension(test.media, test.data); got != test.want {
			t.Errorf("%s: got %q, want %q", test.name, got, test.want)
		}
	}
}

func TestFileContentTypePrefersTheExtension(t *testing.T) {
	// The bytes are a PNG; the name says webp. What Google is told has to be
	// what the file is called, because MMS refuses types by name.
	if got := fileContentType("/tmp/sticker.webp", pngPixel); got != "image/webp" {
		t.Errorf("got %q, want image/webp", got)
	}
	if got := fileContentType("/tmp/whatever", pngPixel); got != "image/png" {
		t.Errorf("sniffed: got %q, want image/png", got)
	}
}

func TestExpandHomePath(t *testing.T) {
	home, err := os.UserHomeDir()
	if err != nil {
		t.Skipf("no home directory: %v", err)
	}
	cases := map[string]string{
		"~/cat.jpg":      filepath.Join(home, "cat.jpg"),
		"~":              home,
		"/tmp/cat.jpg":   "/tmp/cat.jpg",
		"relative.jpg":   "relative.jpg",
		"~notme/cat.jpg": "~notme/cat.jpg",
	}
	for given, want := range cases {
		if got := expandHomePath(given); got != want {
			t.Errorf("expandHomePath(%q): got %q, want %q", given, got, want)
		}
	}
}
