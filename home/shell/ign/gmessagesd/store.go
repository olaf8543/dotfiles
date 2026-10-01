package main

import (
	"database/sql"
	"encoding/json"
	"fmt"
	"path/filepath"
	"strings"
	"time"

	_ "modernc.org/sqlite"
)

// The daemon's durable copy of what it has seen.
//
// Threads survive a restart, and a session Google has rejected leaves the
// panel showing the last good list rather than nothing. A thread's history is
// paged out of here first and from Google only where the store cannot vouch
// for it: see gap_before below, and ADR-0001 in
// ~/.scratch/TASK-messages-history-modes/.
//
// It answers the same two reads the backend interface does -- conversations,
// and one thread's messages -- so a network that cannot be queried at all would
// look to the protocol exactly like one that can.

// storeSchema is the whole database. Applied on every open, so a fresh machine
// and an existing one take the same path.
//
// Keep in sync with: the Conversation and Message structs in wire.go. A column
// per field, in field order, except that media and reactions are held as their
// wire JSON -- they are lists that are only ever read and written whole, and a
// table each would buy queries nothing here asks. The media JSON holds what
// describes an attachment (name, kind, mime, size, width, height) and nothing
// about its file: the file, and what is needed to fetch it, are in the
// attachments table, keyed by the message and the attachment's place in it.
//
// Attachments are keyed by place rather than by media id because Google sends
// some with no media id yet, and while it is empty it is not unique.
const storeSchema = `
CREATE TABLE IF NOT EXISTS conversations (
    account           TEXT    NOT NULL,
    id                TEXT    NOT NULL,
    name              TEXT    NOT NULL,
    snippet           TEXT    NOT NULL,
    timestamp         INTEGER NOT NULL,
    unread            INTEGER NOT NULL,
    pinned            INTEGER NOT NULL,
    is_group          INTEGER NOT NULL,
    read_only         INTEGER NOT NULL,
    kind              TEXT    NOT NULL,
    latest_message_id TEXT    NOT NULL,
    avatar_path       TEXT    NOT NULL,
    avatar_colour     TEXT    NOT NULL,
    avatar_people     TEXT    NOT NULL DEFAULT '[]',
    PRIMARY KEY (account, id)
);

CREATE TABLE IF NOT EXISTS messages (
    account         TEXT    NOT NULL,
    id              TEXT    NOT NULL,
    conversation_id TEXT    NOT NULL,
    text            TEXT    NOT NULL,
    timestamp       INTEGER NOT NULL,
    outgoing        INTEGER NOT NULL,
    sender          TEXT    NOT NULL,
    status          TEXT    NOT NULL,
    reply_to        TEXT    NOT NULL DEFAULT '',
    media           TEXT    NOT NULL,
    reactions       TEXT    NOT NULL,
    PRIMARY KEY (account, id)
);

-- (timestamp, id) is the order a thread is read in, here and in the panel,
-- so paging is a walk along this index.
DROP INDEX IF EXISTS messages_by_thread;
CREATE INDEX IF NOT EXISTS messages_in_order
    ON messages (account, conversation_id, timestamp, id);

CREATE TABLE IF NOT EXISTS attachments (
    account            TEXT    NOT NULL,
    message_id         TEXT    NOT NULL,
    idx                INTEGER NOT NULL,
    media_id           TEXT    NOT NULL DEFAULT '',
    decryption_key     BLOB,
    thumbnail_id       TEXT    NOT NULL DEFAULT '',
    thumbnail_key      BLOB,
    action_message_id  TEXT    NOT NULL DEFAULT '',
    mime               TEXT    NOT NULL DEFAULT '',
    path               TEXT    NOT NULL DEFAULT '',
    thumbnail_path     TEXT    NOT NULL DEFAULT '',
    original_path      TEXT    NOT NULL DEFAULT '',
    downloaded_at      INTEGER,
    PRIMARY KEY (account, message_id, idx)
);
`

// addedColumns are the columns added to the schema above after a database had
// already been made from it. `CREATE TABLE IF NOT EXISTS` leaves an existing
// table exactly as it is, so a column added later has to be added on open.
// Shape: {table => {column => the rest of its declaration}}.
//
// messages.gap_before is whether the store can vouch for what comes just
// before a message: 0 when the next older row in its thread, by (timestamp,
// id), really is the message before it, or when there is no older row and the
// message is the start of the thread; 1 when there may be messages in between
// that the store never saw, because they arrived while the daemon was not
// running. Every row starts at 1. Google pages set it to 0 (see PutPage), and
// nothing but a deletion sets it back.
var addedColumns = map[string]map[string]string{
	"messages":      {"reply_to": "TEXT NOT NULL DEFAULT ''", "gap_before": "INTEGER NOT NULL DEFAULT 1"},
	"conversations": {"avatar_people": "TEXT NOT NULL DEFAULT '[]'"},
}

// addMissingColumns brings an older database up to the schema above.
func addMissingColumns(db *sql.DB) error {
	for table, columns := range addedColumns {
		present, err := columnNames(db, table)
		if err != nil {
			return err
		}
		for column, declaration := range columns {
			if present[column] {
				continue
			}
			if _, err = db.Exec(fmt.Sprintf("ALTER TABLE %s ADD COLUMN %s %s", table, column, declaration)); err != nil {
				return fmt.Errorf("add %s.%s: %w", table, column, err)
			}
		}
	}
	return nil
}

func columnNames(db *sql.DB, table string) (map[string]bool, error) {
	rows, err := db.Query(fmt.Sprintf("PRAGMA table_info(%s)", table))
	if err != nil {
		return nil, fmt.Errorf("read the columns of %s: %w", table, err)
	}
	defer rows.Close()
	names := map[string]bool{}
	for rows.Next() {
		var index int
		var name, kind string
		var notNull, primaryKey int
		var fallback any
		if err = rows.Scan(&index, &name, &kind, &notNull, &fallback, &primaryKey); err != nil {
			return nil, fmt.Errorf("read a column of %s: %w", table, err)
		}
		names[name] = true
	}
	return names, rows.Err()
}

// Store is the message database. Safe to use from any goroutine: database/sql
// pools connections, and sqlite in WAL mode reads while another connection
// writes.
//
// A nil *Store is a daemon running without one, which is what a database that
// would not open leaves behind. Every method tolerates it: Google still works
// entirely from the wire, and the daemon says so at startup rather than
// refusing to run.
type Store struct {
	db *sql.DB
}

// OpenStore opens the database at `path`, creating it and its schema if they
// are not there.
func OpenStore(path string) (*Store, error) {
	// WAL so a read never waits on the write that a pushed message triggers;
	// busy_timeout so a write that does collide waits rather than failing.
	db, err := sql.Open("sqlite", path+"?_pragma=journal_mode(WAL)&_pragma=busy_timeout(5000)&_pragma=foreign_keys(1)")
	if err != nil {
		return nil, fmt.Errorf("open message store: %w", err)
	}
	if _, err = db.Exec(storeSchema); err != nil {
		db.Close()
		return nil, fmt.Errorf("create message store schema: %w", err)
	}
	if err = addMissingColumns(db); err != nil {
		db.Close()
		return nil, err
	}
	store := &Store{db: db}
	if err = store.importMediaPaths(); err != nil {
		db.Close()
		return nil, err
	}
	if err = store.purgeDeletedMessages(); err != nil {
		db.Close()
		return nil, err
	}
	if err = store.forgetPreviewsRecordedAsFiles(); err != nil {
		db.Close()
		return nil, err
	}
	return store, nil
}

// OpenMemoryStore is a store that lasts as long as the daemon, for one whose
// database file would not open. One connection, because each connection to
// an in-memory database is a database of its own.
func OpenMemoryStore() (*Store, error) {
	db, err := sql.Open("sqlite", ":memory:")
	if err != nil {
		return nil, fmt.Errorf("open message store in memory: %w", err)
	}
	db.SetMaxOpenConns(1)
	if _, err = db.Exec(storeSchema); err != nil {
		db.Close()
		return nil, fmt.Errorf("create message store schema: %w", err)
	}
	if err = addMissingColumns(db); err != nil {
		db.Close()
		return nil, err
	}
	return &Store{db: db}, nil
}

// storePath is where the database lives.
// Example: "/home/oh/.local/state/gmessagesd/messages.db".
func storePath() (string, error) {
	dir, err := stateDir()
	if err != nil {
		return "", err
	}
	return filepath.Join(dir, "messages.db"), nil
}

func (s *Store) Close() error {
	if s == nil {
		return nil
	}
	return s.db.Close()
}

// PutConversations writes threads through, replacing what is held for each id.
// A whole list at once, in one transaction, because that is how a refresh
// arrives and a half-written list is worse than the old one.
func (s *Store) PutConversations(account string, convs []Conversation) error {
	if s == nil {
		return nil
	}
	if len(convs) == 0 {
		return nil
	}
	return s.inTransaction(func(tx *sql.Tx) error {
		for _, conv := range convs {
			if err := putConversation(tx, account, conv); err != nil {
				return err
			}
		}
		return nil
	})
}

const putConversationSQL = `
INSERT INTO conversations
    (account, id, name, snippet, timestamp, unread, pinned, is_group,
     read_only, kind, latest_message_id, avatar_path, avatar_colour,
     avatar_people)
VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)
ON CONFLICT (account, id) DO UPDATE SET
    name = excluded.name, snippet = excluded.snippet,
    timestamp = excluded.timestamp, unread = excluded.unread,
    pinned = excluded.pinned, is_group = excluded.is_group,
    read_only = excluded.read_only, kind = excluded.kind,
    latest_message_id = excluded.latest_message_id,
    avatar_path = excluded.avatar_path, avatar_colour = excluded.avatar_colour,
    avatar_people = excluded.avatar_people`

func putConversation(tx *sql.Tx, account string, conv Conversation) error {
	people, err := marshalColumn(conv.AvatarPeople)
	if err != nil {
		return fmt.Errorf("store conversation %q avatar people: %w", conv.ID, err)
	}
	_, err = tx.Exec(putConversationSQL,
		account, conv.ID, conv.Name, conv.Snippet, conv.Timestamp,
		conv.Unread, conv.Pinned, conv.Group, conv.ReadOnly, conv.Kind,
		conv.LatestMessageID, conv.AvatarPath, conv.AvatarColour, people)
	if err != nil {
		return fmt.Errorf("store conversation %q: %w", conv.ID, err)
	}
	return nil
}

const conversationsSQL = `
SELECT id, name, snippet, timestamp, unread, pinned, is_group, read_only,
       kind, latest_message_id, avatar_path, avatar_colour, avatar_people
FROM conversations WHERE account = ?
ORDER BY pinned DESC, timestamp DESC
LIMIT ?`

// Conversations reads a thread list back in the panel's own order: pinned
// first, then newest first.
func (s *Store) Conversations(account string, count int) ([]Conversation, error) {
	if s == nil {
		return nil, nil
	}
	rows, err := s.db.Query(conversationsSQL, account, limitOrAll(count))
	if err != nil {
		return nil, fmt.Errorf("read conversations: %w", err)
	}
	defer rows.Close()

	var convs []Conversation
	for rows.Next() {
		var conv Conversation
		var people string
		if err = rows.Scan(&conv.ID, &conv.Name, &conv.Snippet, &conv.Timestamp,
			&conv.Unread, &conv.Pinned, &conv.Group, &conv.ReadOnly, &conv.Kind,
			&conv.LatestMessageID, &conv.AvatarPath, &conv.AvatarColour, &people); err != nil {
			return nil, fmt.Errorf("read conversation row: %w", err)
		}
		if err = json.Unmarshal([]byte(people), &conv.AvatarPeople); err != nil {
			return nil, fmt.Errorf("read conversation %q avatar people: %w", conv.ID, err)
		}
		convs = append(convs, conv)
	}
	return convs, rows.Err()
}

// PutMessages writes messages through, replacing what is held for each id.
//
// Replacing rather than adding is the whole contract: Google re-sends a whole
// message as its reactions and its delivery status change, so the same id
// arriving again is an update to one bubble and never a second bubble.
//
// This is the write for pushes. A new row gets gap_before 1, because a push
// says nothing about what came before it, and a row already held keeps its
// own: the upsert never names the column.
func (s *Store) PutMessages(account string, messages []Message) error {
	if s == nil {
		return nil
	}
	if len(messages) == 0 {
		return nil
	}
	return s.inTransaction(func(tx *sql.Tx) error {
		for _, message := range messages {
			if err := putMessage(tx, account, message); err != nil {
				return err
			}
		}
		return nil
	})
}

const putMessageSQL = `
INSERT INTO messages
    (account, id, conversation_id, text, timestamp, outgoing, sender,
     status, reply_to, media, reactions)
VALUES (?,?,?,?,?,?,?,?,?,?,?)
ON CONFLICT (account, id) DO UPDATE SET
    conversation_id = excluded.conversation_id, text = excluded.text,
    timestamp = excluded.timestamp, outgoing = excluded.outgoing,
    sender = excluded.sender, status = excluded.status,
    reply_to = excluded.reply_to, media = excluded.media,
    reactions = excluded.reactions`

func putMessage(tx *sql.Tx, account string, message Message) error {
	media, err := marshalColumn(describingFieldsOnly(message.Media))
	if err != nil {
		return fmt.Errorf("store message %q media: %w", message.ID, err)
	}
	reactions, err := marshalColumn(message.Reactions)
	if err != nil {
		return fmt.Errorf("store message %q reactions: %w", message.ID, err)
	}
	_, err = tx.Exec(putMessageSQL,
		account, message.ID, message.ConversationID, message.Text,
		message.Timestamp, message.Outgoing, message.Sender,
		message.Status, message.ReplyTo, media, reactions)
	if err != nil {
		return fmt.Errorf("store message %q: %w", message.ID, err)
	}
	return nil
}

const messagesSQL = `
SELECT account, id, conversation_id, text, timestamp, outgoing, sender,
       status, reply_to, media, reactions
FROM messages WHERE account = ? AND conversation_id = ?
ORDER BY timestamp DESC, id DESC
LIMIT ?`

// Messages reads a thread's most recent messages, oldest first, which is
// reading order for a chat view. The newest are what a thread view wants, so
// the query takes them from the newest end and the result is turned around.
func (s *Store) Messages(account, conversationID string, count int) ([]Message, error) {
	if s == nil {
		return nil, nil
	}
	rows, err := s.db.Query(messagesSQL, account, conversationID, limitOrAll(count))
	if err != nil {
		return nil, fmt.Errorf("read messages: %w", err)
	}
	defer rows.Close()

	var newestFirst []Message
	for rows.Next() {
		message, err := scanMessage(rows)
		if err != nil {
			return nil, err
		}
		newestFirst = append(newestFirst, message)
	}
	if err = rows.Err(); err != nil {
		return nil, err
	}
	return intoReadingOrder(newestFirst), nil
}

// Message is one stored message, and false for one the store does not hold.
func (s *Store) Message(account, messageID string) (Message, bool, error) {
	if s == nil {
		return Message{}, false, nil
	}
	rows, err := s.db.Query(`SELECT account, id, conversation_id, text, timestamp, outgoing, sender,
        status, reply_to, media, reactions
        FROM messages WHERE account = ? AND id = ?`, account, messageID)
	if err != nil {
		return Message{}, false, fmt.Errorf("read message %q: %w", messageID, err)
	}
	defer rows.Close()
	if !rows.Next() {
		return Message{}, false, rows.Err()
	}
	message, err := scanMessage(rows)
	return message, err == nil, err
}

func scanMessage(rows *sql.Rows) (Message, error) {
	var message Message
	var media, reactions string
	if err := rows.Scan(&message.Account, &message.ID, &message.ConversationID, &message.Text,
		&message.Timestamp, &message.Outgoing, &message.Sender,
		&message.Status, &message.ReplyTo, &media, &reactions); err != nil {
		return Message{}, fmt.Errorf("read message row: %w", err)
	}
	if err := unmarshalLists(&message, media, reactions); err != nil {
		return Message{}, err
	}
	return message, nil
}

func unmarshalLists(message *Message, media, reactions string) error {
	if err := json.Unmarshal([]byte(media), &message.Media); err != nil {
		return fmt.Errorf("read message %q media: %w", message.ID, err)
	}
	if err := json.Unmarshal([]byte(reactions), &message.Reactions); err != nil {
		return fmt.Errorf("read message %q reactions: %w", message.ID, err)
	}
	return nil
}

// describingFieldsOnly is a message's attachments without their file fields,
// which belong to the attachments table. Copied rather than cleared in place:
// the caller still sends the message with its files on the wire.
func describingFieldsOnly(media []Media) []Media {
	if len(media) == 0 {
		return media
	}
	described := make([]Media, len(media))
	for i, item := range media {
		item.Path, item.Original, item.State = "", "", ""
		described[i] = item
	}
	return described
}

// DeleteMessage drops a message and its attachment rows, for a deletion that
// has taken on the phone. The files stay: they belong to the cache, and the
// same bytes may be another message's attachment too.
//
// The message's successor takes on its gap: a gap below the deleted message is
// now below the successor, and dropping the row must not bridge it.
func (s *Store) DeleteMessage(account, messageID string) error {
	if s == nil {
		return nil
	}
	return s.inTransaction(func(tx *sql.Tx) error {
		return deleteMessage(tx, account, messageID)
	})
}

const successorGapSQL = `
UPDATE messages SET gap_before = 1
WHERE account = ? AND conversation_id = ? AND id = (
    SELECT id FROM messages
    WHERE account = ? AND conversation_id = ? AND (timestamp, id) > (?, ?)
    ORDER BY timestamp, id LIMIT 1)`

func deleteMessage(tx *sql.Tx, account, messageID string) error {
	var conversationID string
	var timestamp int64
	var gapBefore bool
	err := tx.QueryRow(`SELECT conversation_id, timestamp, gap_before FROM messages
        WHERE account = ? AND id = ?`, account, messageID).Scan(&conversationID, &timestamp, &gapBefore)
	if err != nil && err != sql.ErrNoRows {
		return fmt.Errorf("read message %q: %w", messageID, err)
	}
	if err == nil && gapBefore {
		if _, err = tx.Exec(successorGapSQL, account, conversationID,
			account, conversationID, timestamp, messageID); err != nil {
			return fmt.Errorf("carry the gap below %q: %w", messageID, err)
		}
	}
	if _, err := tx.Exec(`DELETE FROM messages WHERE account = ? AND id = ?`, account, messageID); err != nil {
		return fmt.Errorf("delete message %q: %w", messageID, err)
	}
	if _, err := tx.Exec(`DELETE FROM attachments WHERE account = ? AND message_id = ?`, account, messageID); err != nil {
		return fmt.Errorf("delete the attachments of %q: %w", messageID, err)
	}
	return nil
}

// forgetPreviewsRecordedAsFiles clears the file an older daemon recorded for
// an attachment that has a thumbnail id and no media id. That file can only
// have been the inline preview (see inlineData), since the full file needs a
// media id. Clearing it, and the download time with it, puts the attachment
// back to pending, so the thumbnail is fetched and the full size asked for.
//
// The preview files stay in the cache. They are named after their bytes and
// nothing points at them any more.
func (s *Store) forgetPreviewsRecordedAsFiles() error {
	_, err := s.db.Exec(`UPDATE attachments SET path = '', original_path = '', downloaded_at = NULL
        WHERE media_id = '' AND thumbnail_id != '' AND (path != '' OR downloaded_at IS NOT NULL)`)
	if err != nil {
		return fmt.Errorf("forget inline previews recorded as files: %w", err)
	}
	return nil
}

// deletedStatus is how Google re-sends a message deleted on the phone: the
// same id, no text, and a timestamp of 0, which would sort it to the start of
// its thread.
const deletedStatus = "MESSAGE_DELETED"

// purgeDeletedMessages drops the deletions an older daemon stored as if they
// were messages. A deletion that arrives now never reaches the table.
func (s *Store) purgeDeletedMessages() error {
	rows, err := s.db.Query(`SELECT account, id FROM messages WHERE status = ?`, deletedStatus)
	if err != nil {
		return fmt.Errorf("find deleted messages: %w", err)
	}
	type held struct{ account, id string }
	var deleted []held
	for rows.Next() {
		var row held
		if err = rows.Scan(&row.account, &row.id); err != nil {
			rows.Close()
			return fmt.Errorf("read a deleted message: %w", err)
		}
		deleted = append(deleted, row)
	}
	rows.Close()
	if err = rows.Err(); err != nil || len(deleted) == 0 {
		return err
	}
	return s.inTransaction(func(tx *sql.Tx) error {
		for _, row := range deleted {
			if err := deleteMessage(tx, row.account, row.id); err != nil {
				return err
			}
		}
		return nil
	})
}

// PutPage stores one page Google answered for a thread, and records that it
// is a run with nothing missing. `page` is in reading order, oldest first.
// `anchorID` is the message the page was fetched before, "" for the newest
// page.
//
// Every message of the page but the oldest knows its predecessor: the page
// message before it. The anchor knows its predecessor too: the page's newest.
// The page's oldest knows nothing new and keeps the flag it had, or 1. An
// empty page fetched before an anchor says the anchor is the start of the
// thread, which is gap_before 0 with no older row.
func (s *Store) PutPage(account, conversationID, anchorID string, page []Message) error {
	if s == nil {
		return nil
	}
	return s.inTransaction(func(tx *sql.Tx) error {
		for i, message := range page {
			if err := putMessage(tx, account, message); err != nil {
				return err
			}
			if i == 0 {
				continue
			}
			if err := markContiguous(tx, account, message.ID); err != nil {
				return err
			}
		}
		if anchorID == "" {
			return nil
		}
		return markContiguous(tx, account, anchorID)
	})
}

func markContiguous(tx *sql.Tx, account, messageID string) error {
	if _, err := tx.Exec(`UPDATE messages SET gap_before = 0 WHERE account = ? AND id = ?`, account, messageID); err != nil {
		return fmt.Errorf("mark %q contiguous: %w", messageID, err)
	}
	return nil
}

// walkStop is why a walk back through a thread stopped.
type walkStop int

const (
	// walkFull is a walk that found as many messages as it was asked for.
	walkFull walkStop = iota
	// walkGap is a walk that reached a message the store cannot vouch for
	// the predecessor of. Google has to be asked what is below it.
	walkGap
	// walkStart is a walk that reached the start of the thread.
	walkStart
)

// historyWalk is what MessagesBefore found.
type historyWalk struct {
	// Messages is newest first, the order the walk took them in.
	Messages []Message
	Stop     walkStop
	// GapBelow is the message the walk could not go past, when Stop is
	// walkGap: the anchor itself, or the oldest of Messages.
	GapBelow Cursor
}

const olderMessagesSQL = `
SELECT account, id, conversation_id, text, timestamp, outgoing, sender,
       status, reply_to, media, reactions, gap_before
FROM messages
WHERE account = ? AND conversation_id = ? AND (timestamp, id) < (?, ?)
ORDER BY timestamp DESC, id DESC
LIMIT ?`

// MessagesBefore walks a thread back from an anchor message, taking up to
// `count` older messages for as long as each step is one the store can vouch
// for, and says where it stopped. The anchor is named by id and timestamp, so
// an anchor the store does not hold is a walk that stops at once, at a gap.
func (s *Store) MessagesBefore(account, conversationID string, anchor Cursor, count int) (historyWalk, error) {
	walk := historyWalk{Stop: walkGap, GapBelow: anchor}
	if s == nil {
		return walk, nil
	}
	var anchorGap bool
	err := s.db.QueryRow(`SELECT gap_before FROM messages WHERE account = ? AND id = ?`,
		account, anchor.ID).Scan(&anchorGap)
	if err == sql.ErrNoRows || (err == nil && anchorGap) {
		return walk, nil
	}
	if err != nil {
		return walk, fmt.Errorf("read the anchor %q: %w", anchor.ID, err)
	}

	rows, err := s.db.Query(olderMessagesSQL, account, conversationID, anchor.Timestamp, anchor.ID, limitOrAll(count))
	if err != nil {
		return walk, fmt.Errorf("read older messages: %w", err)
	}
	defer rows.Close()
	for rows.Next() {
		message, gapBefore, err := scanMessageWithGap(rows)
		if err != nil {
			return walk, err
		}
		walk.Messages = append(walk.Messages, message)
		if gapBefore {
			walk.GapBelow = Cursor{ID: message.ID, Timestamp: message.Timestamp}
			if len(walk.Messages) == count {
				walk.Stop = walkFull
			}
			return walk, rows.Err()
		}
	}
	if err = rows.Err(); err != nil {
		return walk, err
	}
	if len(walk.Messages) == count {
		walk.Stop = walkFull
	} else {
		// Every step was vouched for and the rows ran out: the last row
		// has no older one, and says it is the start.
		walk.Stop = walkStart
	}
	return walk, nil
}

func scanMessageWithGap(rows *sql.Rows) (Message, bool, error) {
	var message Message
	var media, reactions string
	var gapBefore bool
	if err := rows.Scan(&message.Account, &message.ID, &message.ConversationID, &message.Text,
		&message.Timestamp, &message.Outgoing, &message.Sender,
		&message.Status, &message.ReplyTo, &media, &reactions, &gapBefore); err != nil {
		return Message{}, false, fmt.Errorf("read message row: %w", err)
	}
	if err := unmarshalLists(&message, media, reactions); err != nil {
		return Message{}, false, err
	}
	return message, gapBefore, nil
}

// attachment is one row of the attachments table: what is needed to fetch an
// attachment, and where its files are once fetched.
type attachment struct {
	MessageID string
	Index     int
	// MediaID and DecryptionKey fetch the full file. Google leaves both empty
	// on a message whose attachment it has not sent yet, or has sent only a
	// thumbnail of.
	MediaID       string
	DecryptionKey []byte
	ThumbnailID   string
	ThumbnailKey  []byte
	// ActionMessageID names the message part, which is what asking Google for
	// the full size of a thumbnail-only image needs.
	ActionMessageID string
	Mime            string
	// Path is the file to draw: the full image, or its JPEG for a HEIC one.
	// Example: "/home/oh/.cache/gmessagesd/media/3f2a1b0c9d8e7f60.jpg".
	Path          string
	ThumbnailPath string
	// OriginalPath is the file as Google sent it, set only when Path is a
	// conversion of it. Example: ".../media/3f2a1b0c9d8e7f60.heic".
	OriginalPath string
	// DownloadedAt is when the full file was first written, in milliseconds,
	// and 0 for never. A row that has it and no file on disk is one the user
	// cleared out of the cache, which is never fetched again unasked.
	DownloadedAt int64
}

// putAttachmentSQL fills in what has arrived and keeps what has not. Google
// re-sends a message as its status changes, sometimes with fewer of an
// attachment's ids than before, and an update must never take a file or a key
// away from a row that already has one.
const putAttachmentSQL = `
INSERT INTO attachments
    (account, message_id, idx, media_id, decryption_key, thumbnail_id,
     thumbnail_key, action_message_id, mime, path, thumbnail_path,
     original_path, downloaded_at)
VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)
ON CONFLICT (account, message_id, idx) DO UPDATE SET
    media_id = CASE WHEN excluded.media_id != '' THEN excluded.media_id ELSE attachments.media_id END,
    decryption_key = COALESCE(excluded.decryption_key, attachments.decryption_key),
    thumbnail_id = CASE WHEN excluded.thumbnail_id != '' THEN excluded.thumbnail_id ELSE attachments.thumbnail_id END,
    thumbnail_key = COALESCE(excluded.thumbnail_key, attachments.thumbnail_key),
    action_message_id = CASE WHEN excluded.action_message_id != '' THEN excluded.action_message_id ELSE attachments.action_message_id END,
    mime = CASE WHEN excluded.mime != '' THEN excluded.mime ELSE attachments.mime END,
    path = CASE WHEN excluded.path != '' THEN excluded.path ELSE attachments.path END,
    thumbnail_path = CASE WHEN excluded.thumbnail_path != '' THEN excluded.thumbnail_path ELSE attachments.thumbnail_path END,
    original_path = CASE WHEN excluded.original_path != '' THEN excluded.original_path ELSE attachments.original_path END,
    downloaded_at = COALESCE(attachments.downloaded_at, excluded.downloaded_at)`

// PutAttachments merges rows into the table. See putAttachmentSQL for what a
// row that already exists keeps.
func (s *Store) PutAttachments(account string, rows []attachment) error {
	if s == nil || len(rows) == 0 {
		return nil
	}
	return s.inTransaction(func(tx *sql.Tx) error {
		for _, row := range rows {
			if err := putAttachment(tx, account, row); err != nil {
				return err
			}
		}
		return nil
	})
}

func putAttachment(tx *sql.Tx, account string, row attachment) error {
	_, err := tx.Exec(putAttachmentSQL,
		account, row.MessageID, row.Index, row.MediaID, nullBytes(row.DecryptionKey),
		row.ThumbnailID, nullBytes(row.ThumbnailKey), row.ActionMessageID, row.Mime,
		row.Path, row.ThumbnailPath, row.OriginalPath, nullMillis(row.DownloadedAt))
	if err != nil {
		return fmt.Errorf("store attachment %d of %q: %w", row.Index, row.MessageID, err)
	}
	return nil
}

const attachmentColumns = `message_id, idx, media_id, decryption_key, thumbnail_id,
    thumbnail_key, action_message_id, mime, path, thumbnail_path, original_path,
    downloaded_at`

// Attachment is one row, and false for an attachment the store has never seen.
func (s *Store) Attachment(account, messageID string, index int) (attachment, bool, error) {
	if s == nil {
		return attachment{}, false, nil
	}
	rows, err := s.db.Query(`SELECT `+attachmentColumns+` FROM attachments
        WHERE account = ? AND message_id = ? AND idx = ?`, account, messageID, index)
	if err != nil {
		return attachment{}, false, fmt.Errorf("read attachment %d of %q: %w", index, messageID, err)
	}
	defer rows.Close()
	if !rows.Next() {
		return attachment{}, false, rows.Err()
	}
	row, err := scanAttachment(rows)
	return row, err == nil, err
}

// Attachments is every row the given messages have, keyed by message id and
// then by index. Shape: {"m1" => {0 => row, 1 => row}}.
func (s *Store) Attachments(account string, messageIDs []string) (map[string]map[int]attachment, error) {
	found := map[string]map[int]attachment{}
	if s == nil || len(messageIDs) == 0 {
		return found, nil
	}
	// One query per batch rather than per message: a page of a hundred
	// messages is read as one.
	const batch = 500
	for start := 0; start < len(messageIDs); start += batch {
		ids := messageIDs[start:min(start+batch, len(messageIDs))]
		args := make([]any, 0, len(ids)+1)
		args = append(args, account)
		for _, id := range ids {
			args = append(args, id)
		}
		query := `SELECT ` + attachmentColumns + ` FROM attachments
            WHERE account = ? AND message_id IN (?` + strings.Repeat(",?", len(ids)-1) + `)`
		if err := s.collectAttachments(found, query, args); err != nil {
			return nil, err
		}
	}
	return found, nil
}

func (s *Store) collectAttachments(found map[string]map[int]attachment, query string, args []any) error {
	rows, err := s.db.Query(query, args...)
	if err != nil {
		return fmt.Errorf("read attachments: %w", err)
	}
	defer rows.Close()
	for rows.Next() {
		row, err := scanAttachment(rows)
		if err != nil {
			return err
		}
		if found[row.MessageID] == nil {
			found[row.MessageID] = map[int]attachment{}
		}
		found[row.MessageID][row.Index] = row
	}
	return rows.Err()
}

func scanAttachment(rows *sql.Rows) (attachment, error) {
	var row attachment
	var downloadedAt sql.NullInt64
	if err := rows.Scan(&row.MessageID, &row.Index, &row.MediaID, &row.DecryptionKey,
		&row.ThumbnailID, &row.ThumbnailKey, &row.ActionMessageID, &row.Mime,
		&row.Path, &row.ThumbnailPath, &row.OriginalPath, &downloadedAt); err != nil {
		return attachment{}, fmt.Errorf("read attachment row: %w", err)
	}
	row.DownloadedAt = downloadedAt.Int64
	return row, nil
}

// importMediaPaths carries the files an older database recorded in the media
// JSON over into the attachments table, once. Those files were downloaded, so
// they are recorded as such: one the user has since cleared is "not
// downloaded" rather than fetched again.
//
// Runs on every open, and costs a read of the media column only while the
// attachments table is still empty.
func (s *Store) importMediaPaths() error {
	var held int
	if err := s.db.QueryRow(`SELECT COUNT(*) FROM attachments`).Scan(&held); err != nil {
		return fmt.Errorf("count attachments: %w", err)
	}
	if held > 0 {
		return nil
	}
	rows, err := s.db.Query(`SELECT account, id, media FROM messages WHERE media LIKE '%"path"%'`)
	if err != nil {
		return fmt.Errorf("read stored media: %w", err)
	}
	type imported struct {
		account string
		row     attachment
	}
	var found []imported
	now := time.Now().UnixMilli()
	for rows.Next() {
		var account, messageID, raw string
		if err = rows.Scan(&account, &messageID, &raw); err != nil {
			rows.Close()
			return fmt.Errorf("read stored media row: %w", err)
		}
		var media []Media
		if json.Unmarshal([]byte(raw), &media) != nil {
			continue
		}
		for index, item := range media {
			if item.Path == "" {
				continue
			}
			found = append(found, imported{account: account, row: attachment{
				MessageID: messageID, Index: index, MediaID: item.ID, Mime: item.Mime,
				Path: item.Path, DownloadedAt: now,
			}})
		}
	}
	rows.Close()
	if err = rows.Err(); err != nil {
		return err
	}
	return s.inTransaction(func(tx *sql.Tx) error {
		for _, item := range found {
			if err := putAttachment(tx, item.account, item.row); err != nil {
				return err
			}
		}
		return nil
	})
}

// inTransaction runs a write, committing it or leaving nothing behind.
func (s *Store) inTransaction(write func(*sql.Tx) error) error {
	tx, err := s.db.Begin()
	if err != nil {
		return fmt.Errorf("begin: %w", err)
	}
	if err = write(tx); err != nil {
		_ = tx.Rollback()
		return err
	}
	return tx.Commit()
}

// marshalColumn is a list held as its wire JSON. An absent list is stored as
// an empty array rather than as NULL, so every read gets the same shape back.
func marshalColumn(value any) (string, error) {
	raw, err := json.Marshal(value)
	if err != nil {
		return "", err
	}
	if string(raw) == "null" {
		return "[]", nil
	}
	return string(raw), nil
}

// nullBytes stores an absent key as NULL, so the upsert can tell "no key in
// this update" from a key.
func nullBytes(value []byte) any {
	if len(value) == 0 {
		return nil
	}
	return value
}

// nullMillis stores "never" as NULL rather than as the epoch.
func nullMillis(value int64) any {
	if value == 0 {
		return nil
	}
	return value
}

// limitOrAll turns a caller's count into a SQL LIMIT, where "no count" means
// everything rather than nothing.
func limitOrAll(count int) int {
	if count <= 0 {
		return -1
	}
	return count
}

// intoReadingOrder reverses a newest-first list in place and returns it.
func intoReadingOrder(newestFirst []Message) []Message {
	for left, right := 0, len(newestFirst)-1; left < right; left, right = left+1, right-1 {
		newestFirst[left], newestFirst[right] = newestFirst[right], newestFirst[left]
	}
	return newestFirst
}
