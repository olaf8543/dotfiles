package main

import (
	"database/sql"
	"encoding/json"
	"fmt"
	"path/filepath"

	_ "modernc.org/sqlite"
)

// The daemon's durable copy of what it has seen.
//
// Google can be asked for a thread whenever, so the store is a cache: threads
// survive a restart, and a session Google has rejected leaves the panel showing
// the last good list rather than nothing.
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
// table each would buy queries nothing here asks.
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

CREATE INDEX IF NOT EXISTS messages_by_thread
    ON messages (account, conversation_id, timestamp);
`

// addedColumns are the columns added to the schema above after a database had
// already been made from it. `CREATE TABLE IF NOT EXISTS` leaves an existing
// table exactly as it is, so a column added later has to be added on open.
// Shape: {table => {column => the rest of its declaration}}.
var addedColumns = map[string]map[string]string{
	"messages": {"reply_to": "TEXT NOT NULL DEFAULT ''"},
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
     read_only, kind, latest_message_id, avatar_path, avatar_colour)
VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)
ON CONFLICT (account, id) DO UPDATE SET
    name = excluded.name, snippet = excluded.snippet,
    timestamp = excluded.timestamp, unread = excluded.unread,
    pinned = excluded.pinned, is_group = excluded.is_group,
    read_only = excluded.read_only, kind = excluded.kind,
    latest_message_id = excluded.latest_message_id,
    avatar_path = excluded.avatar_path, avatar_colour = excluded.avatar_colour`

func putConversation(tx *sql.Tx, account string, conv Conversation) error {
	_, err := tx.Exec(putConversationSQL,
		account, conv.ID, conv.Name, conv.Snippet, conv.Timestamp,
		conv.Unread, conv.Pinned, conv.Group, conv.ReadOnly, conv.Kind,
		conv.LatestMessageID, conv.AvatarPath, conv.AvatarColour)
	if err != nil {
		return fmt.Errorf("store conversation %q: %w", conv.ID, err)
	}
	return nil
}

const conversationsSQL = `
SELECT id, name, snippet, timestamp, unread, pinned, is_group, read_only,
       kind, latest_message_id, avatar_path, avatar_colour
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
		if err = rows.Scan(&conv.ID, &conv.Name, &conv.Snippet, &conv.Timestamp,
			&conv.Unread, &conv.Pinned, &conv.Group, &conv.ReadOnly, &conv.Kind,
			&conv.LatestMessageID, &conv.AvatarPath, &conv.AvatarColour); err != nil {
			return nil, fmt.Errorf("read conversation row: %w", err)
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
	media, err := marshalColumn(message.Media)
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
SELECT id, conversation_id, text, timestamp, outgoing, sender,
       status, reply_to, media, reactions
FROM messages WHERE account = ? AND conversation_id = ?
ORDER BY timestamp DESC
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

func scanMessage(rows *sql.Rows) (Message, error) {
	var message Message
	var media, reactions string
	if err := rows.Scan(&message.ID, &message.ConversationID, &message.Text,
		&message.Timestamp, &message.Outgoing, &message.Sender,
		&message.Status, &message.ReplyTo, &media, &reactions); err != nil {
		return Message{}, fmt.Errorf("read message row: %w", err)
	}
	if err := json.Unmarshal([]byte(media), &message.Media); err != nil {
		return Message{}, fmt.Errorf("read message %q media: %w", message.ID, err)
	}
	if err := json.Unmarshal([]byte(reactions), &message.Reactions); err != nil {
		return Message{}, fmt.Errorf("read message %q reactions: %w", message.ID, err)
	}
	return message, nil
}

// DeleteMessage drops a message, for a deletion that has taken on the phone.
func (s *Store) DeleteMessage(account, messageID string) error {
	if s == nil {
		return nil
	}
	_, err := s.db.Exec(`DELETE FROM messages WHERE account = ? AND id = ?`, account, messageID)
	if err != nil {
		return fmt.Errorf("delete message %q: %w", messageID, err)
	}
	return nil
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
