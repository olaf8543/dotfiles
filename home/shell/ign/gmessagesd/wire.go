package main

import (
	"strings"

	"go.mau.fi/mautrix-gmessages/pkg/libgm/gmproto"
)

// The JSON shapes below are the daemon's contract with the QML front end.
//
// Keep in sync with: ../../services/Messages.qml
//
// Every timestamp is milliseconds since the epoch, so QML can hand it straight
// to `new Date(...)`. libgm reports microseconds, which JavaScript cannot hold
// exactly.

// accountGoogle names the network this daemon carries. Every thread, message
// and command says which network it belongs to, and the panel keys a thread by
// (account, id) rather than by id alone, so a second network can be added
// without either side changing shape.
const accountGoogle = "google"

// Request is one command from the front end. Fields not relevant to the
// command are omitted.
//
// Example: {"id":7,"cmd":"messages","account":"google","conversation":"7|abc","limit":50}
type Request struct {
	ID  int64  `json:"id"`
	Cmd string `json:"cmd"`
	// Account is the network the command is for. "" means Google, so a front
	// end that predates the second network still works.
	Account      string `json:"account,omitempty"`
	Conversation string `json:"conversation,omitempty"`
	Message      string `json:"message,omitempty"`
	Text         string `json:"text,omitempty"`
	Limit        int    `json:"limit,omitempty"`
	// Emoji is the reaction to add or take back. Example: "\U0001f44d".
	Emoji string `json:"emoji,omitempty"`
	// Remove turns a react command into taking the emoji back.
	Remove bool `json:"remove,omitempty"`
	// Path is a file to send with a message. Example: "/home/oh/cat.jpg".
	Path string `json:"path,omitempty"`
	// Index is which attachment of Message a media command downloads, from 0.
	// Attachments are named by place rather than by media id, because Google
	// sends some with no media id yet.
	Index int `json:"index,omitempty"`
	// Reply is the message a send command is a reply to, by its id, or "" for
	// a message that replies to nothing. RCS only: an SMS thread has no reply
	// of its own and Google drops the field.
	Reply string `json:"reply,omitempty"`
	// Before turns a messages command into a read of the page older than
	// this message, from the store where it can vouch for the history and
	// from Google where it cannot. Nil is the newest page.
	Before *Cursor `json:"before,omitempty"`
	// Cached answers a newest-page messages command from the store alone,
	// without asking Google, so a thread can be drawn the moment it opens.
	Cached bool `json:"cached,omitempty"`
}

// Cursor names a message by what it sorts by, so a read can start from a
// message the store does not hold.
type Cursor struct {
	ID string `json:"id"`
	// Timestamp is milliseconds since the epoch, like every other.
	Timestamp int64 `json:"timestamp"`
}

// Response answers exactly one Request, echoing its id.
type Response struct {
	ID            int64          `json:"id"`
	OK            bool           `json:"ok"`
	Error         string         `json:"error,omitempty"`
	Status        *Status        `json:"status,omitempty"`
	Conversations []Conversation `json:"conversations,omitempty"`
	Messages      []Message      `json:"messages,omitempty"`
	// Accounts is what an accounts command answers: the networks this daemon
	// carries, in the order the panel should tab through them.
	Accounts []Account `json:"accounts,omitempty"`
	// Path is where a media command put the file it downloaded.
	Path string `json:"path,omitempty"`
	// Media is the attachment a media command was about, in its new state.
	Media *Media `json:"media,omitempty"`
	// More answers a messages command: false once the page reaches the start
	// of the thread, true while there may be older messages. Absent from
	// every other answer.
	More *bool `json:"more,omitempty"`
}

// Account is one network the daemon carries, which is one tab in the panel.
type Account struct {
	// Name is the wire name every command carries. Example: "google".
	Name string `json:"name"`
	// Label is what the tab says. Example: "Google".
	Label string `json:"label"`
	// Icon is the Material symbol on the tab. Example: "chat".
	Icon   string `json:"icon"`
	Status Status `json:"status"`
}

// Event is an unsolicited push.
//
// Kinds: "status", "conversation", "message", "typing", "media", and
// "reload" -- which asks the panel to re-read an account's thread list, for a
// change too large to push thread by thread.
//
// "media" is one attachment changing state, a download landing or failing,
// and carries ConversationID, MessageID, Index and Attachment rather than the
// whole message. It is small on purpose: a thread read starts a burst of
// downloads, and the hub drops what does not fit its buffer. One that is
// dropped costs nothing lasting, since the next read of the thread describes
// the attachment from the store.
type Event struct {
	Event string `json:"event"`
	// Account is the network the event is about, for the kinds that do not
	// carry a payload naming it themselves.
	Account      string        `json:"account,omitempty"`
	Status       *Status       `json:"status,omitempty"`
	Conversation *Conversation `json:"conversation,omitempty"`
	Message      *Message      `json:"message,omitempty"`
	Typing       *Typing       `json:"typing,omitempty"`
	// ConversationID, MessageID and Index name the attachment a "media" event
	// is about. Index is a pointer so that the first attachment still says 0.
	ConversationID string `json:"conversationId,omitempty"`
	MessageID      string `json:"messageId,omitempty"`
	Index          *int   `json:"index,omitempty"`
	Attachment     *Media `json:"media,omitempty"`
}

// Typing is one person starting or stopping typing in a thread.
//
// Never stored: it says what somebody is doing this moment, and a notice read
// back out of the database after a restart would be a lie.
type Typing struct {
	// Account is the network this is on. Example: "google".
	Account        string `json:"account"`
	ConversationID string `json:"conversationId"`
	// Participant is who is typing, by the id the thread names them with, or
	// their bare number for somebody the thread does not list. It is the key
	// the panel holds one typist under, so two people typing at once in a
	// group do not overwrite each other.
	Participant string `json:"participant"`
	// Sender is their name, "" for a number the thread does not name. A
	// one-to-one thread has only one person it could be, so the panel says so
	// without a name either way.
	Sender string `json:"sender,omitempty"`
	// Active is false for Google's STOPPED_TYPING, which arrives when the
	// phone bothers to send it. The panel expires a start on its own, because
	// most stops never arrive at all.
	Active bool `json:"typing"`
}

// Status is one account's health, not the phone's. It names its own account so
// that a pushed status says which tab it is about.
type Status struct {
	Account         string `json:"account,omitempty"`
	Paired          bool   `json:"paired"`
	Connected       bool   `json:"connected"`
	PhoneResponding bool   `json:"phoneResponding"`
	Error           string `json:"error,omitempty"`
}

// Conversation is one thread in the list view.
type Conversation struct {
	// Account is the network this thread is on. Example: "google".
	Account         string `json:"account"`
	ID              string `json:"id"`
	Name            string `json:"name"`
	Snippet         string `json:"snippet"`
	Timestamp       int64  `json:"timestamp"`
	Unread          bool   `json:"unread"`
	Pinned          bool   `json:"pinned"`
	Group           bool   `json:"group"`
	ReadOnly        bool   `json:"readOnly"`
	Kind            string `json:"kind"`
	LatestMessageID string `json:"latestMessageId,omitempty"`
	// AvatarPath is a cached contact photo, "" for a thread that has none.
	// Photos arrive after the list does, as an updated conversation event.
	// Example: "/home/oh/.cache/gmessagesd/avatars/3f2a1b0c....jpg".
	AvatarPath string `json:"avatarPath,omitempty"`
	// AvatarColour is the colour Google gives the thread's monogram, which is
	// what the panel draws when there is no photo. Example: "#1a73e8".
	AvatarColour string `json:"avatarColour,omitempty"`
	// AvatarPeople is who a group with no picture of its own is drawn as: the
	// first few people in it, which the panel piles into one circle. Empty for
	// a thread that has one picture to draw, whether or not it has arrived.
	AvatarPeople []AvatarPerson `json:"avatarPeople,omitempty"`
}

// AvatarPerson is one face in a group's pile of them.
type AvatarPerson struct {
	// Name is what the thread calls them, which the panel draws a monogram
	// from when there is no photo. Example: "Ada Lovelace".
	Name string `json:"name"`
	// AvatarPath is their cached contact photo, "" for someone who has none.
	// Photos arrive after the list does, as an updated conversation event.
	AvatarPath string `json:"avatarPath,omitempty"`
}

// Message is one bubble in the thread view.
type Message struct {
	// Account is the network this message is on. Example: "google".
	Account        string `json:"account"`
	ID             string `json:"id"`
	ConversationID string `json:"conversationId"`
	Text           string `json:"text"`
	Timestamp      int64  `json:"timestamp"`
	Outgoing       bool   `json:"outgoing"`
	Sender         string `json:"sender"`
	Status         string `json:"status"`
	// ReplyTo is the message this one replies to, by its id, or "" for a
	// message that replies to nothing. Google sends the id alone -- what the
	// replied-to message said is not on the wire -- so the quote is drawn from
	// the thread the panel is already holding.
	ReplyTo string `json:"replyTo,omitempty"`
	// Media is the message's attachments, in the order it carries them.
	Media []Media `json:"media,omitempty"`
	// Reactions is one entry per distinct emoji on the message.
	Reactions []Reaction `json:"reactions,omitempty"`
}

// Media is one attachment on a message.
//
// Path is empty until a file is in the cache: an image is downloaded as its
// thread is read, because the panel draws it inline, and anything else waits
// for a media command, because the panel only needs the file to open it.
type Media struct {
	// ID is Google's media id, "" for an attachment Google has sent only a
	// thumbnail of, or nothing of yet.
	ID string `json:"id"`
	// State is what the panel can do with it. One of:
	//   "ready"          Path is the full file.
	//   "thumbnail"      Path is Google's thumbnail; the full file is coming.
	//   "pending"        never downloaded, and can be.
	//   "waiting"        Google has not sent the attachment yet.
	//   "notDownloaded"  downloaded once, and the file has since been
	//                    deleted from the cache. Only fetched when asked.
	//   "failed"         the last download failed.
	// See attachmentState in media.go.
	State string `json:"state,omitempty"`
	// Path is the file to draw: the full image, its thumbnail in state
	// "thumbnail", or the JPEG made from a HEIC one.
	// Example: "/home/oh/.cache/gmessagesd/media/3f2a1b0c9d8e7f60.jpg".
	Path string `json:"path,omitempty"`
	// Original is the file as Google sent it, set only when Path is a
	// conversion of it: the HEIC behind a JPEG. Opening the attachment opens
	// this one.
	Original string `json:"original,omitempty"`
	// Name is the file name Google reports. Example: "IMG_20260904.jpg".
	Name string `json:"name,omitempty"`
	// Kind is how the panel draws it: "image", "video", "audio" or "file".
	Kind string `json:"kind"`
	// Mime is Google's content type, "" for an attachment it does not name.
	// Example: "image/jpeg".
	Mime   string `json:"mime,omitempty"`
	Width  int    `json:"width,omitempty"`
	Height int    `json:"height,omitempty"`
	Size   int64  `json:"size,omitempty"`
}

// Reaction is one emoji on a message, and how many people sent it.
type Reaction struct {
	Emoji string `json:"emoji"`
	Count int    `json:"count"`
	// Mine is set when this account sent it, which is what lets the panel take
	// it back rather than add it again.
	Mine bool `json:"mine"`
}

// selfParticipants is the set of participant ids this account sends as.
// Shape: {"11|+15551234567" => {}}.
type selfParticipants map[string]struct{}

func (s selfParticipants) has(participantID string) bool {
	_, ok := s[participantID]
	return ok
}

// microsToMillis converts a libgm timestamp to what JavaScript's Date expects.
func microsToMillis(micros int64) int64 {
	return micros / 1000
}

func convertConversation(conv *gmproto.Conversation) Conversation {
	return Conversation{
		Account:         accountGoogle,
		ID:              conv.GetConversationID(),
		Name:            conversationDisplayName(conv),
		Snippet:         singleLine(conv.GetLatestMessage().GetDisplayContent()),
		Timestamp:       microsToMillis(conv.GetLastMessageTimestamp()),
		Unread:          conv.GetUnread(),
		Pinned:          conv.GetPinned(),
		Group:           conv.GetIsGroupChat(),
		ReadOnly:        conv.GetReadOnly(),
		Kind:            conv.GetType().String(),
		LatestMessageID: conv.GetLatestMessageID(),
		AvatarColour:    avatarHexColour(conv.GetAvatarHexColor()),
	}
}

// avatarHexColour normalises Google's monogram colour into something a QML
// colour property accepts, and drops anything that is not a hex triplet.
func avatarHexColour(value string) string {
	digits := strings.TrimPrefix(value, "#")
	if len(digits) != 6 {
		return ""
	}
	for _, digit := range digits {
		if !strings.ContainsRune("0123456789abcdefABCDEF", digit) {
			return ""
		}
	}
	return "#" + digits
}

// conversationDisplayName falls back to the participants' names, because a
// thread with an uncontacted number carries an empty name.
func conversationDisplayName(conv *gmproto.Conversation) string {
	if name := conv.GetName(); name != "" {
		return name
	}
	var names []string
	for _, participant := range conv.GetParticipants() {
		if participant.GetIsMe() {
			continue
		}
		names = append(names, participantDisplayName(participant))
	}
	if len(names) == 0 {
		return conv.GetConversationID()
	}
	return strings.Join(names, ", ")
}

// typingFrom is the wire form of a typing notice. `conv` is the cached thread
// it is in, which is what turns Google's bare number into a participant and a
// name, and `self` is the participant ids this account sends as.
//
// Answers nil for a notice there is nothing to say about:
//
//   - One about a thread the daemon is not holding. Telling this account's own
//     typing from anyone else's needs the thread's record of who is who, and
//     without it the notice could announce the user typing on their own phone.
//     The cost is an indicator a few seconds late: the long poll starts before
//     the thread list is seeded, and a stored thread the panel is showing is
//     not in that cache either, so a notice can arrive with no thread to read.
//     The phone repeats a start every few seconds, and the next one lands once
//     the thread is there.
//   - One this account sent, which the phone reports back when the SIM is a
//     participant of the thread. Google's own flag answers that when it is
//     set, and the SIM participants answer it when it is not, which is the
//     same pair isOutgoing trusts for a message.
//   - One that identifies nobody, having neither a participant nor a number.
//     Two of those in one group would collapse onto the same key and show one
//     person typing where there are two.
func typingFrom(conv *gmproto.Conversation, evt *gmproto.TypingData, self selfParticipants) *Typing {
	if conv == nil || evt.GetConversationID() == "" {
		return nil
	}
	participant := participantByNumber(conv, evt.GetUser().GetNumber())
	if participant.GetIsMe() || self.has(participant.GetID().GetParticipantID()) {
		return nil
	}
	// The id the thread names them with, or their number for somebody the
	// thread does not list.
	key := participant.GetID().GetParticipantID()
	if key == "" {
		key = evt.GetUser().GetNumber()
	}
	if key == "" {
		return nil
	}
	return &Typing{
		Account:        accountGoogle,
		ConversationID: evt.GetConversationID(),
		Participant:    key,
		Sender:         participantDisplayName(participant),
		Active:         evt.GetType() == gmproto.TypingTypes_STARTED_TYPING,
	}
}

// participantByNumber is the thread's record of the person on a number, or nil
// for a number it does not list. Matched on the last digits rather than
// outright, because a typing notice carries the number in whatever form the
// phone holds it and the participant record can carry another.
//
// A record Google marks invisible answers only when no visible one matches: a
// thread can list the same number twice, and the visible record is the one
// carrying the name. Among several of a kind the first visible one wins and the
// last invisible one does, both arbitrarily, because nothing distinguishes them
// and a thread that lists one number three times is already telling us little.
func participantByNumber(conv *gmproto.Conversation, number string) *gmproto.Participant {
	key := numberKey(number)
	if key == "" {
		return nil
	}
	var invisible *gmproto.Participant
	for _, participant := range conv.GetParticipants() {
		if numberKey(participant.GetID().GetNumber()) != key {
			continue
		}
		if participant.GetIsVisible() {
			return participant
		}
		invisible = participant
	}
	return invisible
}

func participantDisplayName(participant *gmproto.Participant) string {
	for _, candidate := range []string{
		participant.GetFullName(),
		participant.GetFirstName(),
		participant.GetFormattedNumber(),
		participant.GetID().GetNumber(),
	} {
		if candidate != "" {
			return candidate
		}
	}
	return participant.GetID().GetParticipantID()
}

// convertMessage is the wire form of a message. `self` is the account's own
// participant ids, which is how a reaction is known to be this account's.
func convertMessage(msg *gmproto.Message, outgoing bool, self selfParticipants) Message {
	return Message{
		Account:        accountGoogle,
		ID:             msg.GetMessageID(),
		ConversationID: msg.GetConversationID(),
		Text:           messageText(msg),
		Timestamp:      microsToMillis(msg.GetTimestamp()),
		Outgoing:       outgoing,
		Sender:         participantDisplayName(msg.GetSenderParticipant()),
		Status:         msg.GetMessageStatus().GetStatus().String(),
		ReplyTo:        msg.GetReplyMessage().GetMessageID(),
		Media:          messageMedia(msg),
		Reactions:      messageReactions(msg, self),
	}
}

// messageText joins the text parts of a message. A message can carry text and
// media both, e.g. a photo with a caption.
func messageText(msg *gmproto.Message) string {
	var parts []string
	for _, info := range msg.GetMessageInfo() {
		if content := info.GetMessageContent(); content != nil {
			parts = append(parts, content.GetContent())
		}
	}
	return strings.Join(parts, "\n")
}

func messageMedia(msg *gmproto.Message) []Media {
	var media []Media
	for _, info := range msg.GetMessageInfo() {
		content := info.GetMediaContent()
		if content == nil {
			continue
		}
		media = append(media, Media{
			ID:     content.GetMediaID(),
			Name:   content.GetMediaName(),
			Kind:   mediaKind(content),
			Mime:   content.GetMimeType(),
			Width:  int(content.GetDimensions().GetWidth()),
			Height: int(content.GetDimensions().GetHeight()),
			Size:   content.GetSize(),
		})
	}
	return media
}

// mediaKind is how the panel should draw an attachment. The content type is
// the answer when Google gives one; otherwise its format enum is named after
// the same families, e.g. "IMAGE_JPEG".
func mediaKind(content *gmproto.MediaContent) string {
	if kind := mediaKindForContentType(content.GetMimeType()); kind != "file" {
		return kind
	}
	return mediaKindForContentType(strings.ReplaceAll(content.GetFormat().String(), "_", "/"))
}

// mediaKindForContentType is how the panel should draw a file of this content
// type: "image", "video", "audio" or "file".
func mediaKindForContentType(contentType string) string {
	family, _, _ := strings.Cut(contentType, "/")
	switch strings.ToLower(family) {
	case "image":
		return "image"
	case "video":
		return "video"
	case "audio":
		return "audio"
	default:
		return "file"
	}
}

// messageReactions folds Google's per-participant entries into one entry per
// emoji. Google names the common ones by an enum and carries anything else as
// its own text.
func messageReactions(msg *gmproto.Message, self selfParticipants) []Reaction {
	var reactions []Reaction
	for _, entry := range msg.GetReactions() {
		emoji := entry.GetData().GetUnicode()
		if emoji == "" {
			emoji = entry.GetData().GetType().Unicode()
		}
		if emoji == "" {
			continue
		}
		reactions = append(reactions, Reaction{
			Emoji: emoji,
			Count: len(entry.GetParticipantIDs()),
			Mine:  containsSelf(entry.GetParticipantIDs(), self),
		})
	}
	return reactions
}

func containsSelf(participantIDs []string, self selfParticipants) bool {
	for _, participantID := range participantIDs {
		if self.has(participantID) {
			return true
		}
	}
	return false
}

// singleLine collapses every run of whitespace into one space. The list gives
// a snippet one line, and Qt draws a newline in it as a second line that
// paints over the row below.
func singleLine(text string) string {
	return strings.Join(strings.Fields(text), " ")
}
