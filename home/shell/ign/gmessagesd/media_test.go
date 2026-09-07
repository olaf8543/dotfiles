package main

import (
	"os"
	"path/filepath"
	"testing"

	"github.com/rs/zerolog"
)

func newTestMediaStore(t *testing.T) *mediaStore {
	t.Helper()
	return &mediaStore{
		dir:   t.TempDir(),
		log:   zerolog.Nop(),
		paths: make(map[string]string),
	}
}

func TestMediaStoreWritesAndRemembers(t *testing.T) {
	store := newTestMediaStore(t)

	if got := store.Path("media-1"); got != "" {
		t.Errorf("an unseen attachment has no path: got %q", got)
	}

	path := store.Store(Media{ID: "media-1", Name: "IMG_0042.JPG", Mime: "image/jpeg"}, pngPixel)
	if filepath.Ext(path) != ".jpg" {
		t.Errorf("extension: got %q, want .jpg from the file name", filepath.Ext(path))
	}
	if got := store.Path("media-1"); got != path {
		t.Errorf("lookup: got %q, want %q", got, path)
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

	first := store.Store(Media{ID: "media-1", Mime: "image/png"}, pngPixel)
	second := store.Store(Media{ID: "media-2", Mime: "image/png"}, pngPixel)
	if first != second {
		t.Errorf("the same bytes belong in one file: got %q and %q", first, second)
	}

	changed := store.Store(Media{ID: "media-3", Mime: "image/png"}, append([]byte{}, append(pngPixel, 0x00)...))
	if changed == first {
		t.Error("different bytes must not share a file, or Qt serves the stale one")
	}
}

func TestMediaStoreWithoutCacheDirectory(t *testing.T) {
	store := &mediaStore{log: zerolog.Nop(), paths: make(map[string]string)}

	if path := store.Store(Media{ID: "media-1"}, pngPixel); path != "" {
		t.Errorf("got %q, want no path", path)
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

func TestWantedUnpromptedOnlyCoversSmallImages(t *testing.T) {
	cases := []struct {
		media Media
		want  bool
	}{
		{media: Media{Kind: "image", Size: 1024}, want: true},
		{media: Media{Kind: "image", Size: maxAutoDownloadBytes + 1}, want: false},
		{media: Media{Kind: "video", Size: 1024}, want: false},
		{media: Media{Kind: "file", Size: 1024}, want: false},
	}
	for _, test := range cases {
		if got := wantedUnprompted(test.media); got != test.want {
			t.Errorf("%+v: got %v, want %v", test.media, got, test.want)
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
