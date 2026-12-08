package main

import (
	"context"
	"crypto/sha256"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"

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
// An image is downloaded as its thread is read, and as it is pushed, because
// the panel draws it in the bubble. Anything else waits for a media command,
// because the panel needs the file only when someone opens it.
//
// Google does not always send the file's own id. A photo can arrive with only
// a thumbnail id, with its bytes inline, or with nothing yet, and the full id
// comes later as an update to the same message. So the daemon follows the
// mautrix bridge (convertGoogleMedia in handlegmessages.go): the full file if
// it has an id, else the thumbnail and a request for the full size, else the
// inline bytes, else nothing until the update arrives.
//
// What is needed to fetch an attachment, and where its files went, live in
// the store's attachments table, so a restart loses neither.

// maxAutoDownloadBytes caps what is fetched without being asked for. A larger
// image is left to the media command, i.e. to someone opening it.
const maxAutoDownloadBytes = 25 << 20

// fullSizeRequestTimeout bounds asking the phone for a thumbnail's full image.
// The image itself arrives later as a message update, not as the answer.
const fullSizeRequestTimeout = time.Minute

// heicConvertTimeout bounds one HEIC to JPEG conversion.
const heicConvertTimeout = time.Minute

// errNotSentYet is an attachment Google has sent nothing to fetch it with.
var errNotSentYet = errors.New("Google has not sent this attachment yet")

// mediaDownloader is the slice of libgm that fetching attachments needs, so
// the fetching can be tested without a phone.
type mediaDownloader interface {
	DownloadMedia(ctx context.Context, mediaID string, decryptionKey []byte) (io.ReadCloser, error)
	GetFullSizeImage(ctx context.Context, messageID, actionMessageID string) (*gmproto.GetFullSizeImageResponse, error)
}

// attachmentKey names one attachment: its message, and its place among that
// message's attachments.
type attachmentKey struct {
	messageID string
	index     int
}

// mediaStore is the on-disk attachment cache. It only writes files: which
// file belongs to which attachment is the store's to remember.
type mediaStore struct {
	// dir is "" when the cache directory could not be created, which turns
	// storing into a no-op and leaves attachments with no file to open.
	dir string
	log zerolog.Logger
}

func newMediaStore(log zerolog.Logger) *mediaStore {
	dir, err := mediaDir()
	if err != nil {
		log.Err(err).Msg("No media cache; attachments will not be openable")
	}
	return &mediaStore{dir: dir, log: log}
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
	return path
}

// StoreDrawable writes an attachment and returns the file to draw, and the
// file as Google sent it when the two differ. Qt cannot decode HEIC, which is
// what an iPhone sends, so a HEIC image gets a JPEG beside it. A conversion
// that fails leaves the HEIC as the file to draw, and the panel falls back to
// naming it.
//
// Whether to convert is decided by the bytes, not by the declared type. An
// attachment declared HEIC can hold a JPEG, which heif-convert refuses on
// every read; that one is written as the .jpg it is and drawn as it stands.
func (s *mediaStore) StoreDrawable(media Media, data []byte) (path, original string) {
	if declaredHEIC(media) && !isHEIF(data) {
		media = asSniffed(media, data)
	}
	path = s.Store(media, data)
	if path == "" || !isHEIF(data) {
		return path, ""
	}
	converted, err := convertHEIC(path)
	if err != nil {
		s.log.Warn().Err(err).Str("path", path).Msg("Could not convert a HEIC image to JPEG")
		return path, ""
	}
	return converted, path
}

func declaredHEIC(media Media) bool {
	if extensionForContentType(media.Mime) == ".heic" || extensionForContentType(media.Mime) == ".heif" {
		return true
	}
	extension := strings.ToLower(filepath.Ext(media.Name))
	return extension == ".heic" || extension == ".heif"
}

// asSniffed is an attachment relabelled with the type its bytes have, so the
// file is named for what it holds.
func asSniffed(media Media, data []byte) Media {
	media.Mime = http.DetectContentType(data)
	media.Name = strings.TrimSuffix(media.Name, filepath.Ext(media.Name))
	return media
}

// heifBrands are the ISO base media brands of HEIF stills and sequences.
var heifBrands = map[string]bool{
	"heic": true, "heix": true, "hevc": true, "hevx": true, "heim": true,
	"heis": true, "hevm": true, "hevs": true, "mif1": true, "msf1": true,
}

// isHEIF reads a file's ftyp box, which a HEIF file opens with: a 4-byte box
// size, "ftyp", then the 4-byte major brand.
func isHEIF(data []byte) bool {
	return len(data) >= 12 && string(data[4:8]) == "ftyp" && heifBrands[string(data[8:12])]
}

// convertHEIC writes a JPEG beside a HEIC file and returns its path. A JPEG
// already there is the same conversion, since the HEIC is named after its own
// bytes.
func convertHEIC(path string) (string, error) {
	jpeg := strings.TrimSuffix(path, filepath.Ext(path)) + ".jpg"
	if info, err := os.Stat(jpeg); err == nil && info.Size() > 0 {
		return jpeg, nil
	}
	ctx, cancel := context.WithTimeout(context.Background(), heicConvertTimeout)
	defer cancel()
	output, err := exec.CommandContext(ctx, "heif-convert", path, jpeg).CombinedOutput()
	if err != nil {
		return "", fmt.Errorf("heif-convert: %w: %s", err, strings.TrimSpace(string(output)))
	}
	return jpeg, nil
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
	case "image/heic", "image/heic-sequence":
		return ".heic"
	case "image/heif", "image/heif-sequence":
		return ".heif"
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

// attachmentsOf is what the store keeps about each attachment of a message,
// in the order the message carries them, which is the order messageMedia
// describes them in.
func attachmentsOf(msg *gmproto.Message) []attachment {
	var rows []attachment
	for _, info := range msg.GetMessageInfo() {
		content := info.GetMediaContent()
		if content == nil {
			continue
		}
		rows = append(rows, attachment{
			MessageID:       msg.GetMessageID(),
			Index:           len(rows),
			MediaID:         content.GetMediaID(),
			DecryptionKey:   content.GetDecryptionKey(),
			ThumbnailID:     content.GetThumbnailMediaID(),
			ThumbnailKey:    content.GetThumbnailDecryptionKey(),
			ActionMessageID: info.GetActionMessageID(),
			Mime:            content.GetMimeType(),
		})
	}
	return rows
}

// inlineData is the bytes a message carries in place of any id, by the
// attachment's index. Shape: {0 => []byte{...}}.
//
// Only when there is neither a media id nor a thumbnail id, the way the
// mautrix bridge reads them. Beside a thumbnail id the inline bytes are a
// preview a few dozen pixels across (48x64 JPEGs under 1 kB, in the store
// that showed it). Taken as the file, it would be drawn blown up to the
// photo's size and opened by `o`, and the real thumbnail and full image would
// never be fetched, because the attachment would already read as ready.
func inlineData(msg *gmproto.Message) map[int][]byte {
	inline := map[int][]byte{}
	index := 0
	for _, info := range msg.GetMessageInfo() {
		content := info.GetMediaContent()
		if content == nil {
			continue
		}
		hasID := content.GetMediaID() != "" || content.GetThumbnailMediaID() != ""
		if data := content.GetMediaData(); len(data) > 0 && !hasID {
			inline[index] = data
		}
		index++
	}
	return inline
}

// rememberAttachments writes what each message says about its attachments
// into the store, before anything describes or downloads them.
//
// Inline bytes are written out as the file there and then, whatever the kind:
// they are already in memory, and the message is the only place they are.
func (b *Bridge) rememberAttachments(msgs []*gmproto.Message) {
	var rows []attachment
	now := time.Now().UnixMilli()
	for _, msg := range msgs {
		inline := inlineData(msg)
		described := messageMedia(msg)
		for _, row := range attachmentsOf(msg) {
			if data, ok := inline[row.Index]; ok {
				row.Path, row.OriginalPath = b.media.StoreDrawable(described[row.Index], data)
				if row.Path != "" {
					row.DownloadedAt = now
				}
			}
			rows = append(rows, row)
		}
	}
	if err := b.store.PutAttachments(accountGoogle, rows); err != nil {
		b.log.Err(err).Msg("Could not store attachments")
	}
}

// attachmentState is what can be done with one attachment right now. See
// Media.State for the values.
//
// Asked of the disk every time, rather than remembered: a cache the user has
// cleared is noticed on the next read, and the next read is all a stat costs.
func attachmentState(row attachment, failed bool) (state, path, original string) {
	switch {
	case row.Path != "" && fileExists(row.Path):
		original = row.OriginalPath
		if original != "" && !fileExists(original) {
			original = ""
		}
		return "ready", row.Path, original
	case row.ThumbnailPath != "" && fileExists(row.ThumbnailPath):
		return "thumbnail", row.ThumbnailPath, ""
	case row.DownloadedAt != 0:
		return "notDownloaded", "", ""
	case !row.fetchable():
		return "waiting", "", ""
	case failed:
		return "failed", "", ""
	default:
		return "pending", "", ""
	}
}

// fetchable is an attachment Google has sent an id and a key for, full or
// thumbnail.
func (row attachment) fetchable() bool {
	return (row.MediaID != "" && len(row.DecryptionKey) > 0) ||
		(row.ThumbnailID != "" && len(row.ThumbnailKey) > 0)
}

func fileExists(path string) bool {
	info, err := os.Stat(path)
	return err == nil && !info.IsDir()
}

// withAttachmentFiles fills in each attachment's state and files from the
// store, for messages about to go out on the wire. One store read for the
// whole batch.
func (b *Bridge) withAttachmentFiles(messages []Message) {
	ids := make([]string, 0, len(messages))
	for _, message := range messages {
		if len(message.Media) > 0 {
			ids = append(ids, message.ID)
		}
	}
	if len(ids) == 0 {
		return
	}
	rows, err := b.store.Attachments(accountGoogle, ids)
	if err != nil {
		b.log.Err(err).Msg("Could not read stored attachments")
	}
	for i := range messages {
		for index := range messages[i].Media {
			b.describeFiles(&messages[i].Media[index], messages[i].ID, index, rows[messages[i].ID])
		}
	}
}

// describeFiles sets one attachment's state and files. An attachment with no
// row is one this daemon has never been told how to fetch, and its media id
// alone does not change that.
func (b *Bridge) describeFiles(media *Media, messageID string, index int, rows map[int]attachment) {
	row, ok := rows[index]
	if !ok {
		row = attachment{MessageID: messageID, Index: index}
	}
	media.State, media.Path, media.Original = attachmentState(row, b.downloadFailed(attachmentKey{messageID, index}))
}

// wantedUnprompted is an attachment the panel draws without being opened,
// small enough to be worth fetching before anyone asks, and fetchable without
// being asked: never downloaded, or drawn as a thumbnail while the full image
// waits. One the user cleared from the cache ("notDownloaded") is fetched only
// when they open it.
func wantedUnprompted(media Media) bool {
	if media.Kind != "image" || media.Size > maxAutoDownloadBytes {
		return false
	}
	return media.State == "pending" || (media.State == "thumbnail" && media.ID != "")
}

// downloadInBackground fetches the images a batch of messages carries, each
// announced with a media event as it lands.
//
// Concurrent because a download is a round trip per attachment and neither a
// thread fetch nor libgm's event handler may wait on it. Safe because the work
// only writes cache files and store rows, both idempotent, and FetchMedia lets
// one download of an attachment run at a time. A failure is skipped until the
// daemon restarts, rather than retried on every read of the thread.
func (b *Bridge) downloadInBackground(ctx context.Context, messages []Message) {
	var wanted []attachmentKey
	conversations := map[string]string{}
	for _, message := range messages {
		for index, media := range message.Media {
			key := attachmentKey{message.ID, index}
			if wantedUnprompted(media) && !b.downloadFailed(key) {
				wanted = append(wanted, key)
				conversations[message.ID] = message.ConversationID
			}
		}
	}
	if len(wanted) == 0 {
		return
	}
	ctx = context.WithoutCancel(ctx)
	go func() {
		for _, key := range wanted {
			_, _ = b.FetchMedia(ctx, conversations[key.messageID], key.messageID, key.index)
		}
	}()
}

// FetchMedia downloads one attachment and returns it in its new state. An
// attachment already on disk is answered without a round trip, and one being
// downloaded already is waited for rather than downloaded twice.
//
// Asking is what fetches an attachment the user cleared from the cache, and
// what fetches one too large or of the wrong kind to fetch unasked.
//
// The transfer runs under no caller's context (see downloadAll), so ctx bounds
// when the work is started rather than how long the transfer may take.
func (b *Bridge) FetchMedia(ctx context.Context, conversationID, messageID string, index int) (Media, error) {
	key := attachmentKey{messageID, index}
	done, first := b.claimDownload(key)
	if !first {
		<-done
		return b.describeAttachment(messageID, index)
	}
	defer b.releaseDownload(key, done)

	if err := ctx.Err(); err != nil {
		return Media{}, err
	}
	row, found, err := b.store.Attachment(accountGoogle, messageID, index)
	if err != nil {
		return Media{}, err
	}
	if !found {
		return Media{}, fmt.Errorf("no attachment %d known on message %q", index, messageID)
	}
	if state, _, _ := attachmentState(row, false); state == "ready" {
		return b.describeAttachment(messageID, index)
	}

	err = b.download(row)
	b.setDownloadFailed(key, err)
	if err != nil {
		b.log.Warn().Err(err).Str("message", messageID).Int("index", index).Str("mime", row.Mime).
			Msg("Failed to download an attachment")
	}
	media, describeErr := b.describeAttachment(messageID, index)
	if describeErr == nil {
		b.publishAttachment(conversationID, messageID, index, media)
	}
	if err != nil {
		return media, fmt.Errorf("download attachment: %w", err)
	}
	return media, describeErr
}

// downloadAll fetches one file whole. The transfer runs under no caller's
// context: callers after the same attachment wait on one download (see
// claimDownload), so one of them giving up must not end it for the rest. The
// HTTP client's own time limit still bounds it.
func (b *Bridge) downloadAll(mediaID string, decryptionKey []byte) ([]byte, error) {
	body, err := b.downloads.DownloadMedia(context.Background(), mediaID, decryptionKey)
	if err != nil {
		return nil, err
	}
	defer body.Close()
	return io.ReadAll(body)
}

// download fetches the best file Google has sent for an attachment and records
// it. A thumbnail is what is fetched while the full id is missing, and the
// full size is asked for on the way.
func (b *Bridge) download(row attachment) error {
	described := Media{Mime: row.Mime}
	switch {
	case row.MediaID != "" && len(row.DecryptionKey) > 0:
		data, err := b.downloadAll(row.MediaID, row.DecryptionKey)
		if err != nil {
			return err
		}
		path, original := b.media.StoreDrawable(described, data)
		if path == "" {
			return fmt.Errorf("could not cache the file")
		}
		return b.store.PutAttachments(accountGoogle, []attachment{{
			MessageID: row.MessageID, Index: row.Index,
			Path: path, OriginalPath: original, DownloadedAt: time.Now().UnixMilli(),
		}})
	case row.ThumbnailID != "" && len(row.ThumbnailKey) > 0:
		if row.ThumbnailPath == "" || !fileExists(row.ThumbnailPath) {
			data, err := b.downloadAll(row.ThumbnailID, row.ThumbnailKey)
			if err != nil {
				return err
			}
			path := b.media.Store(described, data)
			if path == "" {
				return fmt.Errorf("could not cache the thumbnail")
			}
			if err = b.store.PutAttachments(accountGoogle, []attachment{{
				MessageID: row.MessageID, Index: row.Index, ThumbnailPath: path,
			}}); err != nil {
				return err
			}
		}
		b.requestFullSize(row)
		return nil
	default:
		return errNotSentYet
	}
}

// requestFullSize asks the phone for the full image behind a thumbnail, once
// per run. The answer is not the image: the phone uploads it, and Google
// re-sends the message with a full media id, which the ordinary push path
// stores and downloads.
func (b *Bridge) requestFullSize(row attachment) {
	if row.ActionMessageID == "" {
		return
	}
	key := attachmentKey{row.MessageID, row.Index}
	b.mu.Lock()
	if _, asked := b.fullSizeAsked[key]; asked {
		b.mu.Unlock()
		return
	}
	b.fullSizeAsked[key] = struct{}{}
	b.mu.Unlock()

	go func() {
		ctx, cancel := context.WithTimeout(context.Background(), fullSizeRequestTimeout)
		defer cancel()
		if _, err := b.downloads.GetFullSizeImage(ctx, row.MessageID, row.ActionMessageID); err != nil {
			b.log.Warn().Err(err).Str("message", row.MessageID).Int("index", row.Index).
				Msg("Could not ask for an image's full size")
		}
	}()
}

// describeAttachment is one attachment as the wire carries it, read back from
// the store.
func (b *Bridge) describeAttachment(messageID string, index int) (Media, error) {
	message, found, err := b.store.Message(accountGoogle, messageID)
	if err != nil {
		return Media{}, err
	}
	if !found || index < 0 || index >= len(message.Media) {
		return Media{}, fmt.Errorf("no attachment %d known on message %q", index, messageID)
	}
	messages := []Message{message}
	b.withAttachmentFiles(messages)
	return messages[0].Media[index], nil
}

// publishAttachment tells the panel one attachment changed state.
func (b *Bridge) publishAttachment(conversationID, messageID string, index int, media Media) {
	b.hub.Publish(Event{
		Event:          "media",
		Account:        accountGoogle,
		ConversationID: conversationID,
		MessageID:      messageID,
		Index:          &index,
		Attachment:     &media,
	})
}

// claimDownload is the first caller's right to download an attachment, and
// for every later caller the channel that closes when that download ends.
func (b *Bridge) claimDownload(key attachmentKey) (done chan struct{}, first bool) {
	b.mu.Lock()
	defer b.mu.Unlock()
	if running, ok := b.downloading[key]; ok {
		return running, false
	}
	done = make(chan struct{})
	b.downloading[key] = done
	return done, true
}

func (b *Bridge) releaseDownload(key attachmentKey, done chan struct{}) {
	b.mu.Lock()
	delete(b.downloading, key)
	b.mu.Unlock()
	close(done)
}

// The last download of each attachment that failed. Held in memory only, so a
// restart tries them all again.
func (b *Bridge) downloadFailed(key attachmentKey) bool {
	b.mu.RLock()
	defer b.mu.RUnlock()
	_, failed := b.failedDownloads[key]
	return failed
}

func (b *Bridge) setDownloadFailed(key attachmentKey, err error) {
	b.mu.Lock()
	defer b.mu.Unlock()
	if err == nil {
		delete(b.failedDownloads, key)
	} else {
		b.failedDownloads[key] = struct{}{}
	}
}

// uploadAttachment reads a file and hands it to Google, returning what a send
// payload carries for it.
func (b *Bridge) uploadAttachment(ctx context.Context, path string) (*gmproto.MediaContent, error) {
	resolved := expandHomePath(path)
	data, err := os.ReadFile(resolved)
	if err != nil {
		return nil, fmt.Errorf("read attachment: %w", err)
	}
	if len(data) == 0 {
		return nil, fmt.Errorf("attachment %q is empty", resolved)
	}
	uploaded, err := b.client.UploadMedia(ctx, data, filepath.Base(resolved), fileContentType(resolved, data))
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
