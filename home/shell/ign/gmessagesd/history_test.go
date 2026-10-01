package main

import (
	"context"
	"fmt"
	"path/filepath"
	"sort"
	"sync"
	"testing"

	"go.mau.fi/mautrix-gmessages/pkg/libgm/gmproto"
)

// The rules these tests hold the store to are ADR-0001's, in
// ~/.scratch/TASK-messages-history-modes/.

// threadMessage is message n of thread c1, at n seconds past the epoch.
func threadMessage(n int) Message {
	return Message{ID: fmt.Sprintf("m%02d", n), ConversationID: "c1", Text: fmt.Sprintf("message %d", n), Timestamp: int64(n) * 1000}
}

func threadMessages(from, to int) []Message {
	var messages []Message
	for n := from; n <= to; n++ {
		messages = append(messages, threadMessage(n))
	}
	return messages
}

func cursorAt(n int) Cursor {
	message := threadMessage(n)
	return Cursor{ID: message.ID, Timestamp: message.Timestamp}
}

// gapFlags is every row's gap_before, by id. Shape: {"m01" => true}.
func gapFlags(t *testing.T, store *Store) map[string]bool {
	t.Helper()
	rows, err := store.db.Query(`SELECT id, gap_before FROM messages`)
	if err != nil {
		t.Fatalf("read flags: %v", err)
	}
	defer rows.Close()
	flags := map[string]bool{}
	for rows.Next() {
		var id string
		var gap bool
		if err = rows.Scan(&id, &gap); err != nil {
			t.Fatalf("read flag: %v", err)
		}
		flags[id] = gap
	}
	return flags
}

func wantGaps(t *testing.T, store *Store, want map[string]bool) {
	t.Helper()
	got := gapFlags(t, store)
	for id, gap := range want {
		if got[id] != gap {
			t.Errorf("%s: gap_before %v, want %v", id, got[id], gap)
		}
	}
}

func walkIDs(walk historyWalk) []string {
	var ids []string
	for _, message := range walk.Messages {
		ids = append(ids, message.ID)
	}
	return ids
}

func TestAPageVouchesForAllButItsOldest(t *testing.T) {
	store := newTestStore(t)
	if err := store.PutPage("google", "c1", "", threadMessages(1, 3)); err != nil {
		t.Fatalf("put page: %v", err)
	}
	wantGaps(t, store, map[string]bool{"m01": true, "m02": false, "m03": false})
}

// The oldest message of a page keeps what it knew: a page fetched later from
// further up does not unlearn that it was vouched for.
func TestAPageLeavesItsOldestFlagAlone(t *testing.T) {
	store := newTestStore(t)
	if err := store.PutPage("google", "c1", "", threadMessages(1, 3)); err != nil {
		t.Fatal(err)
	}
	if err := store.PutPage("google", "c1", "", threadMessages(2, 4)); err != nil {
		t.Fatal(err)
	}
	wantGaps(t, store, map[string]bool{"m02": false, "m03": false, "m04": false})
}

func TestTheAnchorOfAPageIsVouchedFor(t *testing.T) {
	store := newTestStore(t)
	if err := store.PutMessages("google", []Message{threadMessage(5)}); err != nil {
		t.Fatal(err)
	}
	if err := store.PutPage("google", "c1", "m05", threadMessages(1, 4)); err != nil {
		t.Fatal(err)
	}
	wantGaps(t, store, map[string]bool{"m01": true, "m04": false, "m05": false})
}

func TestAnEmptyPageMarksTheStartOfTheThread(t *testing.T) {
	store := newTestStore(t)
	if err := store.PutMessages("google", []Message{threadMessage(1)}); err != nil {
		t.Fatal(err)
	}
	if err := store.PutPage("google", "c1", "m01", nil); err != nil {
		t.Fatal(err)
	}
	walk, err := store.MessagesBefore("google", "c1", cursorAt(1), 10)
	if err != nil {
		t.Fatal(err)
	}
	if walk.Stop != walkStart || len(walk.Messages) != 0 {
		t.Errorf("got %v stopping %v, want the start of the thread", walkIDs(walk), walk.Stop)
	}
}

func TestAPushIsAGapAndAnUpdateKeepsTheFlag(t *testing.T) {
	store := newTestStore(t)
	if err := store.PutMessages("google", []Message{threadMessage(9)}); err != nil {
		t.Fatal(err)
	}
	if err := store.PutPage("google", "c1", "", threadMessages(1, 3)); err != nil {
		t.Fatal(err)
	}
	// Google re-sends a message as its status changes, which is a push of a
	// row already held.
	update := threadMessage(2)
	update.Status = "OUTGOING_DISPLAYED"
	if err := store.PutMessages("google", []Message{update}); err != nil {
		t.Fatal(err)
	}
	wantGaps(t, store, map[string]bool{"m09": true, "m02": false})
}

func TestADeletionCarriesItsGapOntoItsSuccessor(t *testing.T) {
	store := newTestStore(t)
	// m01 gap, m02 and m03 vouched for, then m04 a push.
	if err := store.PutPage("google", "c1", "", threadMessages(1, 3)); err != nil {
		t.Fatal(err)
	}
	if err := store.PutMessages("google", []Message{threadMessage(4)}); err != nil {
		t.Fatal(err)
	}

	// Deleting a vouched-for message leaves its successor vouched for.
	if err := store.DeleteMessage("google", "m02"); err != nil {
		t.Fatal(err)
	}
	wantGaps(t, store, map[string]bool{"m03": false})

	// Deleting one with a gap below it moves the gap up.
	if err := store.DeleteMessage("google", "m01"); err != nil {
		t.Fatal(err)
	}
	wantGaps(t, store, map[string]bool{"m03": true})

	// The successor's own gap stands either way.
	if err := store.DeleteMessage("google", "m03"); err != nil {
		t.Fatal(err)
	}
	wantGaps(t, store, map[string]bool{"m04": true})
}

func TestAWalkStopsAtAGap(t *testing.T) {
	store := newTestStore(t)
	if err := store.PutPage("google", "c1", "", threadMessages(1, 3)); err != nil {
		t.Fatal(err)
	}
	if err := store.PutPage("google", "c1", "", threadMessages(5, 8)); err != nil {
		t.Fatal(err)
	}
	walk, err := store.MessagesBefore("google", "c1", cursorAt(8), 10)
	if err != nil {
		t.Fatal(err)
	}
	if got := walkIDs(walk); !equalStrings(got, []string{"m07", "m06", "m05"}) {
		t.Errorf("got %v, want the run down to the gap", got)
	}
	if walk.Stop != walkGap || walk.GapBelow.ID != "m05" {
		t.Errorf("stopped %v below %q, want a gap below m05", walk.Stop, walk.GapBelow.ID)
	}
}

func TestAWalkFromAnUnvouchedAnchorStopsAtOnce(t *testing.T) {
	store := newTestStore(t)
	if err := store.PutPage("google", "c1", "", threadMessages(1, 3)); err != nil {
		t.Fatal(err)
	}
	if err := store.PutMessages("google", []Message{threadMessage(4)}); err != nil {
		t.Fatal(err)
	}
	walk, err := store.MessagesBefore("google", "c1", cursorAt(4), 10)
	if err != nil {
		t.Fatal(err)
	}
	if len(walk.Messages) != 0 || walk.Stop != walkGap || walk.GapBelow.ID != "m04" {
		t.Errorf("got %v stopping %v below %q", walkIDs(walk), walk.Stop, walk.GapBelow.ID)
	}
}

func TestAWalkStopsWhenFull(t *testing.T) {
	store := newTestStore(t)
	if err := store.PutPage("google", "c1", "", threadMessages(1, 9)); err != nil {
		t.Fatal(err)
	}
	walk, err := store.MessagesBefore("google", "c1", cursorAt(9), 3)
	if err != nil {
		t.Fatal(err)
	}
	if got := walkIDs(walk); walk.Stop != walkFull || !equalStrings(got, []string{"m08", "m07", "m06"}) {
		t.Errorf("got %v stopping %v", got, walk.Stop)
	}
}

// Two messages in one millisecond are told apart by id, here and in the panel.
func TestAThreadReadsInTimestampThenIDOrder(t *testing.T) {
	store := newTestStore(t)
	same := []Message{
		{ID: "b", ConversationID: "c1", Timestamp: 5},
		{ID: "a", ConversationID: "c1", Timestamp: 5},
		{ID: "c", ConversationID: "c1", Timestamp: 4},
	}
	if err := store.PutMessages("google", same); err != nil {
		t.Fatal(err)
	}
	messages, err := store.Messages("google", "c1", 0)
	if err != nil {
		t.Fatal(err)
	}
	var order []string
	for _, message := range messages {
		order = append(order, message.ID)
	}
	if !equalStrings(order, []string{"c", "a", "b"}) {
		t.Errorf("got %v", order)
	}
}

// Google re-sends a message deleted on the phone with status MESSAGE_DELETED
// and timestamp 0. An older daemon stored those, at the start of the thread.
func TestOpeningTheStoreDropsDeletedMessages(t *testing.T) {
	path := filepath.Join(t.TempDir(), "messages.db")
	store, err := OpenStore(path)
	if err != nil {
		t.Fatal(err)
	}
	if err = store.PutMessages("google", []Message{
		{ID: "gone", ConversationID: "c1", Status: deletedStatus},
		threadMessage(1),
	}); err != nil {
		t.Fatal(err)
	}
	store.Close()

	store, err = OpenStore(path)
	if err != nil {
		t.Fatal(err)
	}
	defer store.Close()
	if _, found, _ := store.Message("google", "gone"); found {
		t.Error("the deleted message is still stored")
	}
	if _, found, _ := store.Message("google", "m01"); !found {
		t.Error("the live message went too")
	}
}

// fakeGoogle answers FetchMessages from one thread's whole history, the way
// Google does: newest first, up to count, older than the cursor.
type fakeGoogle struct {
	mu      sync.Mutex
	history []*gmproto.Message
	// fetches is every cursor asked for, "" for the newest page.
	fetches []string
	// ignoresCursor answers every read with the newest page.
	ignoresCursor bool
}

func newFakeGoogle(from, to int) *fakeGoogle {
	google := &fakeGoogle{}
	for n := from; n <= to; n++ {
		message := threadMessage(n)
		google.history = append(google.history, &gmproto.Message{
			MessageID: message.ID, ConversationID: "c1", Timestamp: message.Timestamp * 1000,
			MessageInfo: []*gmproto.MessageInfo{{Data: &gmproto.MessageInfo_MessageContent{
				MessageContent: &gmproto.MessageContent{Content: message.Text},
			}}},
		})
	}
	return google
}

func (g *fakeGoogle) FetchMessages(ctx context.Context, conversationID string, count int64, cursor *gmproto.Cursor) (*gmproto.ListMessagesResponse, error) {
	g.mu.Lock()
	defer g.mu.Unlock()
	asked := ""
	if cursor != nil {
		asked = cursor.GetLastItemID()
	}
	g.fetches = append(g.fetches, asked)
	var older []*gmproto.Message
	for _, msg := range g.history {
		if cursor == nil || g.ignoresCursor || microsToMillis(msg.GetTimestamp()) < cursor.GetLastItemTimestamp() {
			older = append(older, msg)
		}
	}
	sort.Slice(older, func(i, j int) bool { return older[i].GetTimestamp() > older[j].GetTimestamp() })
	if int64(len(older)) > count {
		older = older[:count]
	}
	return &gmproto.ListMessagesResponse{Messages: older}, nil
}

func (g *fakeGoogle) fetched() []string {
	g.mu.Lock()
	defer g.mu.Unlock()
	return append([]string(nil), g.fetches...)
}

func newHistoryBridge(t *testing.T, google *fakeGoogle) *Bridge {
	t.Helper()
	bridge := newMediaBridge(t, newFakeDownloader(nil))
	bridge.pages = google
	return bridge
}

func pageIDs(page MessagePage) []string {
	var ids []string
	for _, message := range page.Messages {
		ids = append(ids, message.ID)
	}
	return ids
}

// History the store has only from pushes costs one Google read per page the
// first time it is paged through, and none after.
func TestPagingBackFillsAGapOnceFromGoogle(t *testing.T) {
	google := newFakeGoogle(1, 20)
	bridge := newHistoryBridge(t, google)
	// The newest page was read from Google; 11 to 13 arrived as pushes while
	// the daemon ran last time, and 14 to 15 were missed altogether.
	if err := bridge.store.PutPage("google", "c1", "", threadMessages(16, 20)); err != nil {
		t.Fatal(err)
	}
	if err := bridge.store.PutMessages("google", threadMessages(11, 13)); err != nil {
		t.Fatal(err)
	}

	page, err := bridge.Messages(context.Background(), "c1", 5, &Cursor{ID: "m16", Timestamp: 16000}, false)
	if err != nil {
		t.Fatal(err)
	}
	if got := pageIDs(page); !equalStrings(got, []string{"m11", "m12", "m13", "m14", "m15"}) {
		t.Errorf("got %v, want the five below m16 with the missed ones filled in", got)
	}
	if !page.More {
		t.Error("more: got false part way up the thread")
	}
	if got := google.fetched(); !equalStrings(got, []string{"m16"}) {
		t.Errorf("Google was asked for %v, want one page below m16", got)
	}

	again, err := bridge.Messages(context.Background(), "c1", 5, &Cursor{ID: "m16", Timestamp: 16000}, false)
	if err != nil {
		t.Fatal(err)
	}
	if !equalStrings(pageIDs(again), pageIDs(page)) {
		t.Errorf("second read: got %v", pageIDs(again))
	}
	if got := google.fetched(); len(got) != 1 {
		t.Errorf("the second read asked Google again: %v", got)
	}
}

func TestPagingBackReachesTheStartOfTheThread(t *testing.T) {
	google := newFakeGoogle(1, 4)
	bridge := newHistoryBridge(t, google)
	if err := bridge.store.PutPage("google", "c1", "", threadMessages(3, 4)); err != nil {
		t.Fatal(err)
	}

	page, err := bridge.Messages(context.Background(), "c1", 10, &Cursor{ID: "m03", Timestamp: 3000}, false)
	if err != nil {
		t.Fatal(err)
	}
	if got := pageIDs(page); !equalStrings(got, []string{"m01", "m02"}) {
		t.Errorf("got %v", got)
	}
	if page.More {
		t.Error("more: got true at the start of the thread")
	}

	// The start is remembered: the next read is the store's alone.
	fetches := len(google.fetched())
	if page, err = bridge.Messages(context.Background(), "c1", 10, &Cursor{ID: "m03", Timestamp: 3000}, false); err != nil || page.More {
		t.Errorf("got (%v, %v)", page, err)
	}
	if len(google.fetched()) != fetches {
		t.Error("reading back to a known start asked Google again")
	}
}

func TestACachedReadNeverAsksGoogle(t *testing.T) {
	google := newFakeGoogle(1, 5)
	bridge := newHistoryBridge(t, google)
	if err := bridge.store.PutMessages("google", threadMessages(1, 5)); err != nil {
		t.Fatal(err)
	}
	page, err := bridge.Messages(context.Background(), "c1", 3, nil, true)
	if err != nil {
		t.Fatal(err)
	}
	if got := pageIDs(page); !equalStrings(got, []string{"m03", "m04", "m05"}) {
		t.Errorf("got %v, want the newest three in reading order", got)
	}
	if len(google.fetched()) != 0 {
		t.Errorf("Google was asked: %v", google.fetched())
	}
}

func TestTheNewestPageIsStoredAsARun(t *testing.T) {
	google := newFakeGoogle(1, 6)
	bridge := newHistoryBridge(t, google)
	page, err := bridge.Messages(context.Background(), "c1", 3, nil, false)
	if err != nil {
		t.Fatal(err)
	}
	if got := pageIDs(page); !equalStrings(got, []string{"m04", "m05", "m06"}) {
		t.Errorf("got %v", got)
	}
	wantGaps(t, bridge.store, map[string]bool{"m04": true, "m05": false, "m06": false})
}

// Google answering a history read with only what is at or after the cursor
// says nothing about what is below, and must not be taken for the start.
func TestAPageOfNothingOlderIsNotTheStart(t *testing.T) {
	google := newFakeGoogle(3, 5)
	google.ignoresCursor = true
	bridge := newHistoryBridge(t, google)
	if err := bridge.store.PutMessages("google", []Message{threadMessage(3)}); err != nil {
		t.Fatal(err)
	}
	page, err := bridge.Messages(context.Background(), "c1", 5, &Cursor{ID: "m03", Timestamp: 3000}, false)
	if err != nil {
		t.Fatal(err)
	}
	if !page.More || page.Problem == "" {
		t.Errorf("got more %v problem %q, want more and a problem", page.More, page.Problem)
	}
	wantGaps(t, bridge.store, map[string]bool{"m03": true})
}

func TestAMessageDeletedOnThePhoneIsDroppedFromTheStore(t *testing.T) {
	bridge := newHistoryBridge(t, newFakeGoogle(1, 1))
	events, unsubscribe := bridge.hub.Subscribe()
	defer unsubscribe()
	if err := bridge.store.PutMessages("google", []Message{threadMessage(1)}); err != nil {
		t.Fatal(err)
	}

	bridge.publishMessage(&gmproto.Message{
		MessageID: "m01", ConversationID: "c1",
		MessageStatus: &gmproto.MessageStatus{Status: gmproto.MessageStatusType_MESSAGE_DELETED},
	})
	if _, found, _ := bridge.store.Message("google", "m01"); found {
		t.Error("the deleted message is still stored")
	}
	if evt := <-events; evt.Message == nil || evt.Message.Status != deletedStatus {
		t.Errorf("got %+v, want the deletion passed on to the panel", evt)
	}
}
