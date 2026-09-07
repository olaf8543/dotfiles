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

	"github.com/rs/zerolog"

	"go.mau.fi/mautrix-gmessages/pkg/libgm/gmproto"
)

// Attachments.
//
// An attachment is a blob behind a media id and a decryption key, so the
// daemon downloads it into the cache directory and the wire carries the file
// path -- the same shape as a contact photo, and for the same reason: base64
// in the JSON would put a whole photo in every message line the panel reads.
//
// An image is downloaded as its thread is read, because the panel draws it in
// the bubble. Anything else waits for a media command, because the panel needs
// the file only when someone opens it.

// maxAutoDownloadBytes caps what is fetched without being asked for. A larger
// image is left to the media command, i.e. to someone opening it.
const maxAutoDownloadBytes = 25 << 20

// mediaStore is the on-disk attachment cache. Every method is safe to call
// from any goroutine.
type mediaStore struct {
	// dir is "" when the cache directory could not be created, which turns
	// storing into a no-op and leaves attachments with no file to open.
	dir string
	log zerolog.Logger

	mu sync.RWMutex
	// paths maps Google's media id to its cached file. Shape:
	// {"1a2b3c" => "/home/oh/.cache/gmessagesd/media/3f2a1b0c9d8e7f60.jpg"}.
	paths map[string]string
}

func newMediaStore(log zerolog.Logger) *mediaStore {
	dir, err := mediaDir()
	if err != nil {
		log.Err(err).Msg("No media cache; attachments will not be openable")
	}
	return &mediaStore{dir: dir, log: log, paths: make(map[string]string)}
}

// Path is the cached file for an attachment, "" for one not downloaded yet.
func (s *mediaStore) Path(mediaID string) string {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.paths[mediaID]
}

// Store writes an attachment and returns its path, "" when there was nothing
// to write or nowhere to write it.
func (s *mediaStore) Store(media Media, data []byte) string {
	if len(data) == 0 || s.dir == "" {
		return ""
	}
	path := filepath.Join(s.dir, mediaFileName(media, data))
	if err := writeFileOnce(path, data); err != nil {
		s.log.Err(err).Str("path", path).Msg("Failed to cache an attachment")
		return ""
	}
	s.mu.Lock()
	s.paths[media.ID] = path
	s.mu.Unlock()
	return path
}

// mediaFileName names a file after its own bytes, so an attachment that is
// resent under a new media id cannot serve a stale file out of Qt's cache.
func mediaFileName(media Media, data []byte) string {
	digest := sha256.Sum256(data)
	return fmt.Sprintf("%x%s", digest[:8], mediaExtension(media, data))
}

// mediaExtension prefers the extension Google's own file name carries, then
// the one its content type implies, and falls back to what the bytes look
// like. Qt and xdg-open both pick their handler by extension.
func mediaExtension(media Media, data []byte) string {
	if named := strings.ToLower(filepath.Ext(media.Name)); looksLikeExtension(named) {
		return named
	}
	if declared := extensionForContentType(media.Mime); declared != "" {
		return declared
	}
	if sniffed := extensionForContentType(http.DetectContentType(data)); sniffed != "" {
		return sniffed
	}
	return ".bin"
}

// looksLikeExtension keeps a file name's own suffix only when it is one: a
// name like "photo.2026-09-04" has a dot without an extension behind it.
func looksLikeExtension(suffix string) bool {
	if len(suffix) < 2 || len(suffix) > 6 || !strings.HasPrefix(suffix, ".") {
		return false
	}
	for _, char := range suffix[1:] {
		isAlphanumeric := (char >= 'a' && char <= 'z') || (char >= '0' && char <= '9')
		if !isAlphanumeric {
			return false
		}
	}
	return true
}

// extensionForContentType names the file after what it holds, for the types
// Google's attachments actually come as. An unknown type answers "".
func extensionForContentType(contentType string) string {
	family, _, _ := strings.Cut(strings.ToLower(strings.TrimSpace(contentType)), ";")
	switch family {
	case "image/jpeg", "image/jpg":
		return ".jpg"
	case "image/png":
		return ".png"
	case "image/gif":
		return ".gif"
	case "image/webp":
		return ".webp"
	case "image/bmp", "image/x-ms-bmp":
		return ".bmp"
	case "video/mp4":
		return ".mp4"
	case "video/3gpp", "video/3gpp2":
		return ".3gp"
	case "video/webm":
		return ".webm"
	case "video/x-matroska":
		return ".mkv"
	case "audio/mpeg", "audio/mp3":
		return ".mp3"
	case "audio/mp4", "audio/aac":
		return ".m4a"
	case "audio/amr":
		return ".amr"
	case "audio/ogg":
		return ".ogg"
	case "application/pdf":
		return ".pdf"
	case "text/vcard", "text/x-vcard":
		return ".vcf"
	case "text/plain":
		return ".txt"
	case "application/zip":
		return ".zip"
	default:
		return ""
	}
}

// FetchMedia downloads one attachment and returns its cached path. An
// attachment already in the cache is answered without a round trip.
//
// libgm's download is not context-aware, so ctx bounds when the work is
// started rather than how long the transfer may take.
func (b *Bridge) FetchMedia(ctx context.Context, mediaID string) (string, error) {
	if path := b.media.Path(mediaID); path != "" {
		return path, nil
	}
	if err := ctx.Err(); err != nil {
		return "", err
	}
	content, ok := b.attachmentContent(mediaID)
	if !ok {
		return "", fmt.Errorf("no attachment known for media %q", mediaID)
	}
	data, err := b.client.DownloadMedia(content.GetMediaID(), content.GetDecryptionKey())
	if err != nil {
		return "", fmt.Errorf("download attachment: %w", err)
	}
	path := b.media.Store(mediaFromContent(content), data)
	if path == "" {
		return "", fmt.Errorf("could not cache attachment %q", mediaID)
	}
	return path, nil
}

// rememberAttachments keeps the messages that carry media, so an attachment
// the panel asks about later still has a decryption key to be fetched with.
func (b *Bridge) rememberAttachments(msgs []*gmproto.Message) {
	b.mu.Lock()
	defer b.mu.Unlock()
	for _, msg := range msgs {
		for _, info := range msg.GetMessageInfo() {
			if content := info.GetMediaContent(); content != nil {
				b.attachments[content.GetMediaID()] = content
			}
		}
	}
}

func (b *Bridge) attachmentContent(mediaID string) (*gmproto.MediaContent, bool) {
	b.mu.RLock()
	defer b.mu.RUnlock()
	content, ok := b.attachments[mediaID]
	return content, ok
}

// fetchImagesInBackground downloads the images a batch of messages carries and
// republishes the messages that gained a file, the way contact photos arrive.
//
// Concurrent because a download is a round trip per attachment and neither a
// thread fetch nor libgm's event handler may wait on it. Safe because the work
// only writes cache files and republishes messages, both idempotent: a
// download that fails leaves the attachment uncached, and the next read of the
// thread asks for it again.
func (b *Bridge) fetchImagesInBackground(ctx context.Context, msgs []*gmproto.Message) {
	if len(msgs) == 0 {
		return
	}
	go b.downloadImages(context.WithoutCancel(ctx), msgs)
}

func (b *Bridge) downloadImages(ctx context.Context, msgs []*gmproto.Message) {
	for _, msg := range msgs {
		if b.downloadMessageImages(ctx, msg) {
			b.publishMessage(msg)
		}
	}
}

// downloadMessageImages caches the images one message carries, and reports
// whether any of them arrived.
func (b *Bridge) downloadMessageImages(ctx context.Context, msg *gmproto.Message) bool {
	arrived := false
	for _, media := range messageMedia(msg) {
		if !wantedUnprompted(media) || b.media.Path(media.ID) != "" {
			continue
		}
		if _, err := b.FetchMedia(ctx, media.ID); err != nil {
			b.log.Debug().Err(err).Str("media_id", media.ID).Msg("Failed to download an image")
			continue
		}
		arrived = true
	}
	return arrived
}

// wantedUnprompted is an attachment the panel draws without being opened, and
// small enough to be worth fetching before anyone asks.
func wantedUnprompted(media Media) bool {
	return media.Kind == "image" && media.Size <= maxAutoDownloadBytes
}

// mediaFromContent is the wire form of one attachment, for the paths that hold
// a MediaContent rather than a whole message.
func mediaFromContent(content *gmproto.MediaContent) Media {
	return Media{
		ID:   content.GetMediaID(),
		Name: content.GetMediaName(),
		Kind: mediaKind(content),
		Mime: content.GetMimeType(),
		Size: content.GetSize(),
	}
}

// uploadAttachment reads a file and hands it to Google, returning what a send
// payload carries for it.
func (b *Bridge) uploadAttachment(path string) (*gmproto.MediaContent, error) {
	resolved := expandHomePath(path)
	data, err := os.ReadFile(resolved)
	if err != nil {
		return nil, fmt.Errorf("read attachment: %w", err)
	}
	if len(data) == 0 {
		return nil, fmt.Errorf("attachment %q is empty", resolved)
	}
	uploaded, err := b.client.UploadMedia(data, filepath.Base(resolved), fileContentType(resolved, data))
	if err != nil {
		return nil, fmt.Errorf("upload attachment: %w", err)
	}
	return uploaded, nil
}

// fileContentType is what to tell Google a file is: the type its extension
// declares, or what its bytes look like.
func fileContentType(path string, data []byte) string {
	if declared, ok := contentTypeByExtension[strings.ToLower(filepath.Ext(path))]; ok {
		return declared
	}
	return http.DetectContentType(data)
}

// contentTypeByExtension is what to declare a picked file as, for the
// extensions worth naming outright; anything else is sniffed. Sniffing alone
// would send a .webp as its own type, which MMS will not carry.
// Shape: {".jpg" => "image/jpeg"}.
var contentTypeByExtension = map[string]string{
	".jpg":  "image/jpeg",
	".jpeg": "image/jpeg",
	".png":  "image/png",
	".gif":  "image/gif",
	".webp": "image/webp",
	".mp4":  "video/mp4",
	".3gp":  "video/3gpp",
	".mp3":  "audio/mpeg",
	".amr":  "audio/amr",
	".pdf":  "application/pdf",
}

// expandHomePath makes a path the panel handed over absolute, so a file can be
// named with a tilde the way it is in a shell.
func expandHomePath(path string) string {
	if path != "~" && !strings.HasPrefix(path, "~/") {
		return path
	}
	home, err := os.UserHomeDir()
	if err != nil {
		return path
	}
	return filepath.Join(home, strings.TrimPrefix(strings.TrimPrefix(path, "~"), "/"))
}
