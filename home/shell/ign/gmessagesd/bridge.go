package main

import (
	"context"
	"errors"
	"fmt"
	"sort"
	"sync"
	"sync/atomic"
	"time"

	"github.com/rs/zerolog"

	"go.mau.fi/mautrix-gmessages/pkg/libgm"
	"go.mau.fi/mautrix-gmessages/pkg/libgm/events"
	"go.mau.fi/mautrix-gmessages/pkg/libgm/gmproto"
	"go.mau.fi/mautrix-gmessages/pkg/libgm/util"
)

// defaultConversationCount is how many threads the list view asks for when it
// does not say.
const defaultConversationCount = 50

// defaultMessageCount is how many messages a thread view asks for when it does
// not say.
const defaultMessageCount = 50

// pageFetcher is the slice of libgm that reading a thread's history needs, so
// paging can be tested without a phone.
type pageFetcher interface {
	FetchMessages(ctx context.Context, conversationID string, count int64, cursor *gmproto.Cursor) (*gmproto.ListMessagesResponse, error)
}

// Bridge owns the libgm client and the cached view of the account that the
// front end reads. Every exported method is safe to call from any goroutine.
type Bridge struct {
	client  *libgm.Client
	auth    *libgm.AuthData
	log     zerolog.Logger
	hub     *Hub
	avatars *avatarStore
	media   *mediaStore

	// statusHolder is this account's health, and the four setters that
	// announce a change to it.
	*statusHolder

	// store is the durable copy of everything read or pushed. For Google it is
	// a cache: it survives a restart, and answers a read Google refuses. It
	// may be nil, which is a daemon whose database would not open.
	store *Store

	// healMu serialises attempts to take the browser's cookies after Google
	// rejects the session; lastHeal and lastHealErr are the most recent
	// attempt, whose failure stands for every rejection inside reauthWindow.
	healMu      sync.Mutex
	lastHeal    time.Time
	lastHealErr error

	// sessionGeneration counts the session replacements this daemon has made,
	// so a caller holding a rejection can tell whether the session it was
	// rejected on is still the one in use. Bumped by a successful heal, by an
	// explicit retry, and by the follower taking a rotation.
	sessionGeneration atomic.Uint64

	mu sync.RWMutex
	// sims maps a self participant id to the SIM that sends as it. Needed to
	// build a send payload.
	sims map[string]*gmproto.SIMCard
	// conversations is the thread list, keyed by conversation id.
	conversations map[string]*gmproto.Conversation

	// downloads and pages are libgm's client, as far as fetching attachments
	// and pages of history go.
	downloads mediaDownloader
	pages     pageFetcher
	// downloading holds one channel per attachment being downloaded, closed
	// when it ends. Every thread read starts its images downloading, and two
	// reads close together would otherwise fetch the same file twice.
	downloading map[attachmentKey]chan struct{}
	// failedDownloads is every attachment whose last download failed, until
	// the daemon restarts.
	failedDownloads map[attachmentKey]struct{}
	// fullSizeAsked is every thumbnail whose full image has been asked for
	// this run. Asking again would only make the phone upload it again.
	fullSizeAsked map[attachmentKey]struct{}
}

func NewBridge(auth *libgm.AuthData, log zerolog.Logger, hub *Hub, store *Store) *Bridge {
	bridge := &Bridge{
		auth:          auth,
		log:           log,
		hub:           hub,
		store:         store,
		avatars:       newAvatarStore(log),
		media:         newMediaStore(log),
		sims:          make(map[string]*gmproto.SIMCard),
		conversations: make(map[string]*gmproto.Conversation),
		statusHolder:  newStatusHolder(accountGoogle, hub),

		downloading:     make(map[attachmentKey]chan struct{}),
		failedDownloads: make(map[attachmentKey]struct{}),
		fullSizeAsked:   make(map[attachmentKey]struct{}),
	}
	// A saved session is a pairing that has already happened; only Google
	// saying otherwise unpairs it.
	bridge.setPaired(true)
	bridge.client = newClient(auth, log.With().Str("component", "libgm").Logger())
	bridge.client.SetEventHandler(bridge.handleEvent)
	bridge.downloads = bridge.client
	bridge.pages = bridge.client
	return bridge
}

// Start connects to Google and seeds the conversation cache. A failure to seed
// is not fatal: the long poll may still recover, and the front end shows the
// error in the status line.
func (b *Bridge) Start(ctx context.Context) error {
	if err := b.Connect(); err != nil {
		return err
	}
	b.Seed(ctx)
	return nil
}

// Connect is the first half of Start: the connection without the thread list.
func (b *Bridge) Connect() error {
	b.loadContactPhotos()
	if err := b.connectTakingBrowserCookiesIfRejected(); err != nil {
		b.setStatusError(fmt.Sprintf("connect: %v", err))
		return fmt.Errorf("connect: %w", err)
	}
	b.setConnected(true)
	return nil
}

// Seed is the second half of Start: it reads the thread list into the cache,
// then asks the panel to read it again. A panel that drew the list while the
// daemon was connecting drew the store's, which is the list as it was when
// the daemon last ran.
func (b *Bridge) Seed(ctx context.Context) {
	if err := b.seedConversations(ctx); err != nil {
		b.log.Err(err).Msg("Failed to seed conversation list")
		b.setStatusError(fmt.Sprintf("list conversations: %v", err))
		return
	}
	b.hub.Publish(Event{Event: "reload", Account: accountGoogle})
}

// seedConversations reads the thread list, and on a session Google rejects
// takes the browser's current cookies and reads it again.
//
// This is the rejection that matters in practice: `Connect` only starts the
// long poll, so stale cookies come back as a 401 on the first real read rather
// than as a failure to connect.
func (b *Bridge) seedConversations(ctx context.Context) error {
	_, err := retryingAfterHeal(b, "the thread list was rejected", func() ([]Conversation, error) {
		return b.refreshConversations(ctx, defaultConversationCount)
	})
	return err
}

// connectTakingBrowserCookiesIfRejected connects, and on a session Google
// rejects takes the browser's current cookies and tries once more. The saved
// cookies are a snapshot of a set the browser keeps rotating, so a daemon
// starting after a rotation is the ordinary case, not an error.
func (b *Bridge) connectTakingBrowserCookiesIfRejected() error {
	err := b.client.Connect(b.longPollContext())
	if err == nil || !looksLikeRejectedSession(err) {
		return err
	}
	source, adoptErr := b.adoptBrowserCookies()
	if adoptErr != nil {
		return fmt.Errorf("%w; %v", err, adoptErr)
	}
	b.log.Info().Str("source", source).Msg("Google rejected the saved cookies; retrying with the browser's")
	return b.client.Connect(b.longPollContext())
}

// longPollContext is what a connection's long poll runs under. It is never
// cancelled, because the poll lives as long as the connection and Disconnect
// is what ends it.
func (b *Bridge) longPollContext() context.Context {
	return b.log.WithContext(context.Background())
}

func (b *Bridge) Stop() {
	b.client.Disconnect()
	if err := saveSession(b.auth); err != nil {
		b.log.Err(err).Msg("Failed to save session on shutdown")
	}
}

// Name, Label and Icon are how this network appears on the wire and on the
// panel's tab.
func (b *Bridge) Name() string  { return accountGoogle }
func (b *Bridge) Label() string { return "Google" }
func (b *Bridge) Icon() string  { return "sms" }

// RefreshConversations re-reads the thread list from Google and replaces the
// cache with it.
func (b *Bridge) RefreshConversations(ctx context.Context, count int) ([]Conversation, error) {
	convs, err := retryingAfterHeal(b, "the thread list was rejected", func() ([]Conversation, error) {
		return b.refreshConversations(ctx, count)
	})
	if err == nil {
		return convs, nil
	}
	return b.storedConversations(count, err)
}

// storedConversations is the last list the daemon saw, for a read Google would
// not answer.
//
// Answering with threads a few minutes old beats answering with nothing: the
// panel already says what is wrong, from the status error the failed heal set,
// so a person gets the error line AND their inbox rather than the error alone.
// A store that is empty or unreadable has nothing better to offer, so the
// failure stands.
func (b *Bridge) storedConversations(count int, wireErr error) ([]Conversation, error) {
	stored, err := b.store.Conversations(accountGoogle, count)
	if err != nil {
		b.log.Err(err).Msg("Could not read the stored thread list")
		return nil, wireErr
	}
	if len(stored) == 0 {
		return nil, wireErr
	}
	b.log.Warn().Err(wireErr).Int("conversations", len(stored)).Msg("Answering the thread list from the store")
	return stored, nil
}

// refreshConversations is the read itself, without the heal around it. What
// reconnecting calls, so that a heal cannot recurse into another heal.
func (b *Bridge) refreshConversations(ctx context.Context, count int) ([]Conversation, error) {
	if count <= 0 {
		count = defaultConversationCount
	}
	resp, err := b.client.ListConversations(ctx, &gmproto.ListConversationsRequest{
		Count:  int64(count),
		Folder: gmproto.ListConversationsRequest_INBOX,
	})
	if err != nil {
		return nil, err
	}
	b.mu.Lock()
	for _, conv := range resp.GetConversations() {
		b.conversations[conv.GetConversationID()] = conv
	}
	b.mu.Unlock()
	b.clearStatusError()
	b.fetchAvatarsInBackground(ctx, resp.GetConversations())
	converted := b.Conversations(count)
	b.rememberConversations(converted)
	return converted, nil
}

// Conversations returns the cached thread list, newest first, pinned on top.
//
// A cache with nothing in it is a daemon that has not read from Google yet
// this run -- it has just started, or its session is rejected -- and the store
// holds what the panel had last time, which is a better first paint than an
// empty inbox.
func (b *Bridge) Conversations(count int) []Conversation {
	if cached := b.cachedConversations(count); len(cached) > 0 {
		return cached
	}
	stored, err := b.store.Conversations(accountGoogle, count)
	if err != nil {
		b.log.Err(err).Msg("Could not read the stored thread list")
		return nil
	}
	return stored
}

func (b *Bridge) cachedConversations(count int) []Conversation {
	b.mu.RLock()
	sorted := make([]*gmproto.Conversation, 0, len(b.conversations))
	for _, conv := range b.conversations {
		sorted = append(sorted, conv)
	}
	b.mu.RUnlock()

	sort.SliceStable(sorted, func(i, j int) bool {
		if sorted[i].GetPinned() != sorted[j].GetPinned() {
			return sorted[i].GetPinned()
		}
		return sorted[i].GetLastMessageTimestamp() > sorted[j].GetLastMessageTimestamp()
	})
	if count > 0 && len(sorted) > count {
		sorted = sorted[:count]
	}
	converted := make([]Conversation, len(sorted))
	for i, conv := range sorted {
		converted[i] = b.describe(conv)
	}
	return converted
}

// maxGapFills bounds how many times one read of older history asks Google to
// fill a gap before answering with what it has. Each fill moves the walk on,
// so this only guards against Google answering in a way that does not.
const maxGapFills = 5

// Messages answers a thread read: the newest page from Google, the newest page
// from the store alone when `cached` is set, or the page older than `before`.
// Pages are in reading order, oldest first.
func (b *Bridge) Messages(ctx context.Context, conversationID string, count int, before *Cursor, cached bool) (MessagePage, error) {
	if count <= 0 {
		count = defaultMessageCount
	}
	switch {
	case before != nil:
		return b.messagesBefore(ctx, conversationID, *before, count)
	case cached:
		return b.cachedMessages(ctx, conversationID, count)
	default:
		messages, err := retryingAfterHeal(b, "a thread read was rejected", func() ([]Message, error) {
			return b.messages(ctx, conversationID, count)
		})
		if err != nil {
			messages, err = b.storedMessages(conversationID, count, err)
		}
		return MessagePage{Messages: messages, More: len(messages) > 0}, err
	}
}

// cachedMessages is the newest page the store holds, gaps and all. It is a
// first paint while Google is asked, and the panel replaces it with Google's
// answer, so it does not have to be a run the store can vouch for.
func (b *Bridge) cachedMessages(ctx context.Context, conversationID string, count int) (MessagePage, error) {
	stored, err := b.store.Messages(accountGoogle, conversationID, count)
	if err != nil {
		return MessagePage{}, err
	}
	b.withAttachmentFiles(stored)
	b.downloadInBackground(ctx, stored)
	return MessagePage{Messages: stored, More: len(stored) > 0}, nil
}

// storedMessages is a thread as the daemon last saw it, for a read Google
// would not answer. Same bargain as the thread list: old messages and an
// error line beat an empty thread and an error line.
func (b *Bridge) storedMessages(conversationID string, count int, wireErr error) ([]Message, error) {
	stored, err := b.store.Messages(accountGoogle, conversationID, count)
	if err != nil {
		b.log.Err(err).Msg("Could not read the stored thread")
		return nil, wireErr
	}
	if len(stored) == 0 {
		return nil, wireErr
	}
	b.log.Warn().Err(wireErr).Int("messages", len(stored)).Msg("Answering a thread from the store")
	b.withAttachmentFiles(stored)
	return stored, nil
}

func (b *Bridge) messages(ctx context.Context, conversationID string, count int) ([]Message, error) {
	resp, err := b.pages.FetchMessages(ctx, conversationID, int64(count), nil)
	if err != nil {
		return nil, err
	}
	return b.storePage(ctx, conversationID, "", resp.GetMessages()), nil
}

// messagesBefore is the page older than an anchor, walked out of the store
// for as long as the store can vouch for each step, with Google asked to fill
// each gap the walk reaches on the way. See ADR-0001.
//
// Google failing part way is answered with what the walk had, `More` set and
// the failure in `Problem`, so the panel can show the error and be scrolled up
// again to retry.
func (b *Bridge) messagesBefore(ctx context.Context, conversationID string, anchor Cursor, count int) (MessagePage, error) {
	var newestFirst []Message
	from := anchor
	for fills := 0; ; fills++ {
		walk, err := b.store.MessagesBefore(accountGoogle, conversationID, from, count-len(newestFirst))
		if err != nil {
			return MessagePage{}, err
		}
		newestFirst = append(newestFirst, walk.Messages...)
		switch {
		case walk.Stop == walkFull:
			return b.historyPage(ctx, newestFirst, true, nil), nil
		case walk.Stop == walkStart:
			return b.historyPage(ctx, newestFirst, false, nil), nil
		case fills == maxGapFills:
			return b.historyPage(ctx, newestFirst, true, fmt.Errorf("gave up after %d reads from Google", fills)), nil
		}
		if err = b.fillGap(ctx, conversationID, walk.GapBelow, count); err != nil {
			b.log.Warn().Err(err).Str("conversation", conversationID).Str("below", walk.GapBelow.ID).
				Msg("Could not read older history from Google")
			return b.historyPage(ctx, newestFirst, true, err), nil
		}
		from = walk.GapBelow
	}
}

// historyPage turns a walk's messages into an answer.
func (b *Bridge) historyPage(ctx context.Context, newestFirst []Message, more bool, problem error) MessagePage {
	messages := intoReadingOrder(newestFirst)
	b.withAttachmentFiles(messages)
	b.downloadInBackground(ctx, messages)
	page := MessagePage{Messages: messages, More: more}
	if problem != nil {
		page.Problem = problem.Error()
	}
	return page
}

// fillGap asks Google for the page below a message the store cannot vouch
// for the predecessor of, and stores it as a run. An empty answer is the start
// of the thread.
func (b *Bridge) fillGap(ctx context.Context, conversationID string, below Cursor, count int) error {
	cursor := &gmproto.Cursor{LastItemID: below.ID, LastItemTimestamp: below.Timestamp}
	resp, err := retryingAfterHeal(b, "a history read was rejected", func() (*gmproto.ListMessagesResponse, error) {
		return b.pages.FetchMessages(ctx, conversationID, int64(count), cursor)
	})
	if err != nil {
		return err
	}
	raw := resp.GetMessages()
	older := olderThan(raw, below.Timestamp)
	// Every message Google sent was at or after the cursor, which says nothing
	// about what is below it. Marking the anchor as the start would hide the
	// rest of the thread for good.
	if len(raw) > 0 && len(older) == 0 {
		return fmt.Errorf("Google answered the page below %q with nothing older", below.ID)
	}
	b.log.Debug().Str("conversation", conversationID).Str("below", below.ID).Int("messages", len(older)).
		Msg("Filled a gap in a thread's history from Google")
	b.storePage(ctx, conversationID, below.ID, older)
	return nil
}

// olderThan drops what Google sends at or after a cursor's time, which it
// does: the cursor is a place to start, not a strict bound. Upstream's backfill
// does the same. `cursorMillis` is milliseconds; proto timestamps are
// microseconds.
func olderThan(newestFirst []*gmproto.Message, cursorMillis int64) []*gmproto.Message {
	var older []*gmproto.Message
	for _, msg := range newestFirst {
		if microsToMillis(msg.GetTimestamp()) < cursorMillis {
			older = append(older, msg)
		}
	}
	return older
}

// storePage stores one page from Google as a run, below `anchorID` or as the
// newest page when it is "", and returns it in reading order with its files.
// Google sends newest first.
//
// In this order: the attachments' keys first, so describing finds them; the
// messages before any download starts, so a download that lands fast is not
// overwritten by the message it belongs to.
func (b *Bridge) storePage(ctx context.Context, conversationID, anchorID string, newestFirst []*gmproto.Message) []Message {
	b.rememberAttachments(newestFirst)
	converted := make([]Message, 0, len(newestFirst))
	for i := len(newestFirst) - 1; i >= 0; i-- {
		msg := newestFirst[i]
		if isDeletion(msg) {
			b.forgetDeleted(msg.GetMessageID())
			continue
		}
		converted = append(converted, b.convertMessage(msg))
	}
	b.withAttachmentFiles(converted)
	if err := b.store.PutPage(accountGoogle, conversationID, anchorID, converted); err != nil {
		b.log.Err(err).Msg("Could not store a page of messages")
	}
	b.downloadInBackground(ctx, converted)
	return converted
}

// isDeletion is Google re-sending a message that was deleted on the phone,
// rather than a message. See deletedStatus.
func isDeletion(msg *gmproto.Message) bool {
	return msg.GetMessageStatus().GetStatus().String() == deletedStatus
}

// forgetDeleted drops a message deleted on the phone. The store mirrors
// Google, so there is no archive of it.
func (b *Bridge) forgetDeleted(messageID string) {
	if err := b.store.DeleteMessage(accountGoogle, messageID); err != nil {
		b.log.Err(err).Str("message", messageID).Msg("Could not drop a message deleted on the phone")
	}
}

// Send posts a message to a thread, with a file attached when attachmentPath
// is not empty, and returns the temporary id the echo will carry.
func (b *Bridge) Send(ctx context.Context, message Outgoing) (string, error) {
	tmpID, err := b.send(ctx, message)
	if err == nil || !looksLikeRejectedSession(err) {
		return tmpID, err
	}
	// A rejected send heals but is NOT sent again, unlike every other command.
	//
	// Google rejects the cookies at the edge, before the message is queued, so
	// re-sending would almost certainly be right -- but "almost certainly" is
	// not good enough when being wrong means a real person gets the same text
	// twice. The heal leaves the session working, and the panel already shows
	// a failed send; pressing enter again is the user's call to make.
	_ = b.healSession("a send was rejected", b.sessionGeneration.Load())
	return "", err
}

func (b *Bridge) send(ctx context.Context, message Outgoing) (string, error) {
	sender, err := b.senderFor(ctx, message.ConversationID)
	if err != nil {
		return "", err
	}
	parts, err := b.messageParts(ctx, message.Text, message.AttachmentPath)
	if err != nil {
		return "", err
	}
	tmpID := util.GenerateTmpID()
	_, err = b.client.SendMessage(ctx, &gmproto.SendMessageRequest{
		ConversationID: message.ConversationID,
		TmpID:          tmpID,
		SIMPayload:     sender.SIMPayload(),
		Reply:          replyPayload(message.ReplyTo),
		MessagePayload: &gmproto.MessagePayload{
			ConversationID: message.ConversationID,
			ParticipantID:  sender.ParticipantID,
			TmpID:          tmpID,
			TmpID2:         tmpID,
			MessageInfo:    parts,
		},
	})
	if err != nil {
		return "", err
	}
	return tmpID, nil
}

// replyPayload is how a send names the message it answers, or nil for one that
// answers nothing. Google takes it on RCS threads and drops it on SMS, where
// there is no reply to draw.
func replyPayload(replyToID string) *gmproto.ReplyPayload {
	if replyToID == "" {
		return nil
	}
	return &gmproto.ReplyPayload{MessageID: replyToID}
}

// messageParts is the payload of one outgoing message: its text, its
// attachment, or both. A message with neither is nothing to send.
func (b *Bridge) messageParts(ctx context.Context, text, attachmentPath string) ([]*gmproto.MessageInfo, error) {
	var parts []*gmproto.MessageInfo
	if text != "" {
		parts = append(parts, &gmproto.MessageInfo{
			Data: &gmproto.MessageInfo_MessageContent{
				MessageContent: &gmproto.MessageContent{Content: text},
			},
		})
	}
	if attachmentPath != "" {
		uploaded, err := b.uploadAttachment(ctx, attachmentPath)
		if err != nil {
			return nil, err
		}
		parts = append(parts, &gmproto.MessageInfo{
			Data: &gmproto.MessageInfo_MediaContent{MediaContent: uploaded},
		})
	}
	if len(parts) == 0 {
		return nil, fmt.Errorf("nothing to send")
	}
	return parts, nil
}

// React adds an emoji to a message, or takes this account's own back.
//
// Google also has a switch action, for replacing a reaction in one call. The
// panel does not use it: it takes the old one back and adds the new one, which
// is two calls with the same outcome and one less state to get wrong.
func (b *Bridge) React(ctx context.Context, conversationID, messageID, emoji string, remove bool) error {
	_, err := retryingAfterHeal(b, "a reaction was rejected", nothingToReturn(func() error {
		return b.react(ctx, conversationID, messageID, emoji, remove)
	}))
	return err
}

func (b *Bridge) react(ctx context.Context, conversationID, messageID, emoji string, remove bool) error {
	sender, err := b.senderFor(ctx, conversationID)
	if err != nil {
		return err
	}
	action := gmproto.SendReactionRequest_ADD
	if remove {
		action = gmproto.SendReactionRequest_REMOVE
	}
	resp, err := b.client.SendReaction(ctx, &gmproto.SendReactionRequest{
		MessageID:    messageID,
		ReactionData: gmproto.MakeReactionData(emoji),
		Action:       action,
		SIMPayload:   sender.SIMPayload(),
	})
	if err != nil {
		return err
	}
	if !resp.GetSuccess() {
		return fmt.Errorf("Google refused the reaction")
	}
	return nil
}

// DeleteMessage removes a message from the thread, on the phone as well.
func (b *Bridge) DeleteMessage(ctx context.Context, messageID string) error {
	_, err := retryingAfterHeal(b, "a deletion was rejected", nothingToReturn(func() error {
		return b.deleteMessage(ctx, messageID)
	}))
	return err
}

func (b *Bridge) deleteMessage(ctx context.Context, messageID string) error {
	resp, err := b.client.DeleteMessage(ctx, messageID)
	if err != nil {
		return err
	}
	if !resp.GetSuccess() {
		return fmt.Errorf("Google refused the deletion")
	}
	if err = b.store.DeleteMessage(accountGoogle, messageID); err != nil {
		b.log.Err(err).Str("message", messageID).Msg("Deleted on the phone but not in the store")
	}
	return nil
}

func (b *Bridge) MarkRead(ctx context.Context, conversationID, messageID string) error {
	_, err := retryingAfterHeal(b, "a read mark was rejected", nothingToReturn(func() error {
		return b.client.MarkRead(ctx, conversationID, messageID)
	}))
	return err
}

// threadSender is who this account sends into one thread as. Both a send and a
// reaction need it.
type threadSender struct {
	// ParticipantID is the thread's default outgoing participant.
	// Example: "11|+15551234567".
	ParticipantID string
	SIM           *gmproto.SIMCard
}

func (s threadSender) SIMPayload() *gmproto.SIMPayload {
	return s.SIM.GetSIMData().GetSIMPayload()
}

func (b *Bridge) senderFor(ctx context.Context, conversationID string) (threadSender, error) {
	conv, err := b.conversation(ctx, conversationID)
	if err != nil {
		return threadSender{}, err
	}
	outgoingID := conv.GetDefaultOutgoingID()
	sim := b.simFor(outgoingID)
	if sim == nil {
		return threadSender{}, fmt.Errorf("no SIM known for outgoing participant %q", outgoingID)
	}
	return threadSender{ParticipantID: outgoingID, SIM: sim}, nil
}

// conversation returns a thread from cache, fetching it if the front end asked
// about one that predates the cached window.
func (b *Bridge) conversation(ctx context.Context, conversationID string) (*gmproto.Conversation, error) {
	if cached := b.cachedConversation(conversationID); cached != nil {
		return cached, nil
	}
	fetched, err := b.client.GetConversation(ctx, conversationID)
	if err != nil {
		return nil, fmt.Errorf("fetch conversation %q: %w", conversationID, err)
	}
	b.storeConversation(fetched)
	return fetched, nil
}

// describe is the wire form of a thread, including the cached contact photo
// that the pure converter cannot know about.
func (b *Bridge) describe(conv *gmproto.Conversation) Conversation {
	converted := convertConversation(conv)
	converted.AvatarPath = b.AvatarPath(conv)
	converted.AvatarPeople = b.AvatarPeople(conv)
	return converted
}

// convertMessage is the wire form of a message without its attachments'
// files, which withAttachmentFiles fills in from the store.
func (b *Bridge) convertMessage(msg *gmproto.Message) Message {
	return convertMessage(msg, b.isOutgoing(msg), b.selfParticipants())
}

// publishMessage handles a pushed message, from any thread: stored, sent to
// the panel, and its images downloaded. Same order as a thread read, for the
// same reasons.
//
// A deletion on the phone arrives the same way. It is dropped from the store
// and still sent on, so the panel can take the bubble down.
func (b *Bridge) publishMessage(msg *gmproto.Message) {
	if isDeletion(msg) {
		b.forgetDeleted(msg.GetMessageID())
		converted := b.convertMessage(msg)
		b.hub.Publish(Event{Event: "message", Message: &converted})
		return
	}
	b.rememberAttachments([]*gmproto.Message{msg})
	converted := []Message{b.convertMessage(msg)}
	b.withAttachmentFiles(converted)
	b.rememberMessages(converted)
	b.hub.Publish(Event{Event: "message", Message: &converted[0]})
	b.downloadInBackground(context.Background(), converted)
}

// publishTyping tells the panel that somebody in a thread is typing.
//
// Nothing is written through to the store, unlike a message: the notice says
// what a person is doing this moment, so one restored from the database on the
// way up would claim they are still at it.
func (b *Bridge) publishTyping(evt *gmproto.TypingData) {
	typing := typingFrom(b.cachedConversation(evt.GetConversationID()), evt, b.selfParticipants())
	if typing == nil {
		return
	}
	b.hub.Publish(Event{Event: "typing", Typing: typing})
}

// rememberConversations and rememberMessages write through to the store.
//
// A store that will not take a write is worth saying so once and carrying on:
// the panel has the data either way, and the cost of the failure is a restart
// that shows less than it could.
func (b *Bridge) rememberConversations(convs []Conversation) {
	if err := b.store.PutConversations(accountGoogle, convs); err != nil {
		b.log.Err(err).Msg("Could not store the thread list")
	}
}

func (b *Bridge) rememberMessages(messages []Message) {
	if err := b.store.PutMessages(accountGoogle, messages); err != nil {
		b.log.Err(err).Msg("Could not store messages")
	}
}

// loadContactPhotos takes the photos out of the vCard export, if a person put
// one there. A missing or unreadable export is not fatal: the panel keeps
// whatever photos the relay gives it.
func (b *Bridge) loadContactPhotos() {
	path := contactsVCardPath()
	if path == "" {
		return
	}
	loaded, err := b.avatars.LoadVCardPhotos(path)
	if err != nil {
		b.log.Warn().Err(err).Str("path", path).Msg("Could not read the vCard export")
		return
	}
	b.log.Info().Int("photos", loaded).Str("path", path).Msg("Read contact photos from the vCard export")
}

func (b *Bridge) publishConversation(conv *gmproto.Conversation) {
	converted := b.describe(conv)
	b.rememberConversations([]Conversation{converted})
	b.hub.Publish(Event{Event: "conversation", Conversation: &converted})
}

// fetchAvatarsInBackground fills in the contact photos the cache is missing.
//
// Concurrent because a photo is a round trip through the phone per contact, and
// neither the thread list nor libgm's event handler may wait on it. Safe
// because the work only ever writes cache files and republishes threads, both
// idempotent: a fetch that fails leaves the subject unknown and the next
// refresh asks again, and the context outlives the caller's own deadline on
// purpose, so a slow photo cannot fail the list that asked for it.
func (b *Bridge) fetchAvatarsInBackground(ctx context.Context, convs []*gmproto.Conversation) {
	if len(convs) == 0 {
		return
	}
	go b.refreshAvatars(context.WithoutCancel(ctx), convs)
}

// cachedConversation is the thread the daemon is already holding, or nil for
// one it has not read. Deliberately no fetch: this is called from libgm's own
// event goroutine, which must not wait on a round trip through the phone.
func (b *Bridge) cachedConversation(conversationID string) *gmproto.Conversation {
	b.mu.RLock()
	defer b.mu.RUnlock()
	return b.conversations[conversationID]
}

func (b *Bridge) storeConversation(conv *gmproto.Conversation) {
	b.mu.Lock()
	b.conversations[conv.GetConversationID()] = conv
	b.mu.Unlock()
}

func (b *Bridge) simFor(participantID string) *gmproto.SIMCard {
	b.mu.RLock()
	defer b.mu.RUnlock()
	if sim, ok := b.sims[participantID]; ok {
		return sim
	}
	// A single-SIM phone is the common case, and its participant id can differ
	// from the thread's default outgoing id on RCS threads.
	if len(b.sims) == 1 {
		for _, only := range b.sims {
			return only
		}
	}
	return nil
}

// isOutgoing reports whether this account sent the message. The sender's own
// flag is authoritative when present; otherwise fall back to matching the
// sender against the SIM participants.
func (b *Bridge) isOutgoing(msg *gmproto.Message) bool {
	if msg.GetSenderParticipant().GetIsMe() {
		return true
	}
	b.mu.RLock()
	defer b.mu.RUnlock()
	_, isSelfParticipant := b.sims[msg.GetParticipantID()]
	return isSelfParticipant
}

// selfParticipants is every participant id this account sends as, which is how
// a reaction is known to be its own.
func (b *Bridge) selfParticipants() selfParticipants {
	b.mu.RLock()
	defer b.mu.RUnlock()
	self := make(selfParticipants, len(b.sims))
	for participantID := range b.sims {
		self[participantID] = struct{}{}
	}
	return self
}

// healInBackground re-reads the browser's cookies and reconnects.
//
// Concurrent because this runs on libgm's own event goroutine, which must not
// wait on a browser read and a fresh connect. Safe because healSession
// serialises attempts and stands by one outcome per window, every step it takes
// is idempotent, and the error is already in the status the caller set -- so
// there is nothing here to hand back.
func (b *Bridge) healInBackground(reason string) {
	generation := b.sessionGeneration.Load()
	go func() {
		_ = b.healSession(reason, generation)
	}()
}

// handleEvent runs on libgm's goroutines, so it must not block.
func (b *Bridge) handleEvent(rawEvt any) {
	switch evt := rawEvt.(type) {
	case *gmproto.Conversation:
		b.storeConversation(evt)
		b.publishConversation(evt)
		b.fetchAvatarsInBackground(context.Background(), []*gmproto.Conversation{evt})
	case *libgm.WrappedMessage:
		b.publishMessage(evt.Message)
	case *gmproto.TypingData:
		b.publishTyping(evt)
	case *gmproto.Settings:
		b.storeSIMs(evt.GetSIMCards())
	case *events.AuthTokenRefreshed:
		b.persistSession("auth token refreshed")
	case *events.PhoneNotResponding:
		b.setPhoneResponding(false)
	case *events.PhoneRespondingAgain:
		b.setPhoneResponding(true)
	case *events.ListenTemporaryError:
		b.setStatusError(fmt.Sprintf("listen error: %v", evt.Error))
		if looksLikeRejectedSession(evt.Error) {
			b.healInBackground("the long poll was rejected")
		}
	case *events.ListenRecovered:
		b.setConnected(true)
		b.clearStatusError()
	case *events.ListenFatalError:
		b.setConnected(false)
		// The phone refusing request after request means it dropped the
		// pairing. The cookies are fine, so healing them cannot help.
		if errors.Is(evt.Error, libgm.ErrPairingPermissionDenied) {
			b.setPaired(false)
			b.setStatusError("the phone no longer accepts this pairing; run `gmessagesd login` again")
			return
		}
		b.setStatusError(fmt.Sprintf("listen failed: %v", evt.Error))
		if looksLikeRejectedSession(evt.Error) {
			b.healInBackground("the long poll was rejected")
		}
	case *events.GaiaLoggedOut:
		b.setPaired(false)
		b.setStatusError("Google logged the session out; run `gmessagesd login` again")
		b.healInBackground("Google logged the session out")
	case *events.BrowserActive:
		b.log.Debug().Str("session_id", evt.SessionID).Msg("Another Messages web session became active")
	default:
		b.log.Trace().Type("event_type", rawEvt).Msg("Unhandled libgm event")
	}
}

func (b *Bridge) storeSIMs(sims []*gmproto.SIMCard) {
	b.mu.Lock()
	b.sims = make(map[string]*gmproto.SIMCard, len(sims))
	for _, sim := range sims {
		b.sims[sim.GetSIMParticipant().GetID()] = sim
	}
	count := len(b.sims)
	b.mu.Unlock()
	b.log.Debug().Int("sim_count", count).Msg("Stored SIM cards")
}

func (b *Bridge) persistSession(reason string) {
	if err := saveSession(b.auth); err != nil {
		b.log.Err(err).Str("reason", reason).Msg("Failed to save session")
	}
}
