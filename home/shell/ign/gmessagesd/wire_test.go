package main

import (
	"context"
	"testing"

	"go.mau.fi/mautrix-gmessages/pkg/libgm/gmproto"
)

func TestConvertConversationUsesName(t *testing.T) {
	got := convertConversation(&gmproto.Conversation{
		ConversationID:       "conv-1",
		Name:                 "Book Club",
		LastMessageTimestamp: 1_700_000_000_000_000,
		LatestMessage:        &gmproto.LatestMessage{DisplayContent: "see you then"},
		Unread:               true,
	})
	if got.Name != "Book Club" {
		t.Errorf("name: got %q, want %q", got.Name, "Book Club")
	}
	if got.Snippet != "see you then" {
		t.Errorf("snippet: got %q", got.Snippet)
	}
	if got.Timestamp != 1_700_000_000_000 {
		t.Errorf("timestamp: got %d, want milliseconds", got.Timestamp)
	}
	if !got.Unread {
		t.Error("expected unread")
	}
}

func TestConvertConversationFallsBackToParticipants(t *testing.T) {
	got := convertConversation(&gmproto.Conversation{
		ConversationID: "conv-2",
		Participants: []*gmproto.Participant{
			{IsMe: true, FullName: "Me"},
			{FullName: "Ada Lovelace"},
			{FormattedNumber: "+1 555 0100"},
		},
	})
	want := "Ada Lovelace, +1 555 0100"
	if got.Name != want {
		t.Errorf("got %q, want %q", got.Name, want)
	}
}

func TestConvertConversationFallsBackToID(t *testing.T) {
	got := convertConversation(&gmproto.Conversation{ConversationID: "conv-3"})
	if got.Name != "conv-3" {
		t.Errorf("got %q, want the conversation id", got.Name)
	}
}

func TestConvertMessageJoinsTextParts(t *testing.T) {
	got := convertMessage(&gmproto.Message{
		MessageID:      "msg-1",
		ConversationID: "conv-1",
		Timestamp:      1_700_000_000_500_000,
		MessageInfo: []*gmproto.MessageInfo{
			{Data: &gmproto.MessageInfo_MediaContent{MediaContent: &gmproto.MediaContent{}}},
			{Data: &gmproto.MessageInfo_MessageContent{
				MessageContent: &gmproto.MessageContent{Content: "first"},
			}},
			{Data: &gmproto.MessageInfo_MessageContent{
				MessageContent: &gmproto.MessageContent{Content: "second"},
			}},
		},
		SenderParticipant: &gmproto.Participant{FirstName: "Ada"},
	}, false, nil)

	if got.Text != "first\nsecond" {
		t.Errorf("text: got %q", got.Text)
	}
	if len(got.Media) != 1 {
		t.Fatalf("media: got %d attachments, want 1", len(got.Media))
	}
	if got.Timestamp != 1_700_000_000_500 {
		t.Errorf("timestamp: got %d, want milliseconds", got.Timestamp)
	}
	if got.Sender != "Ada" {
		t.Errorf("sender: got %q", got.Sender)
	}
}

func TestParticipantDisplayNameFallsBackToParticipantID(t *testing.T) {
	got := participantDisplayName(&gmproto.Participant{
		ID: &gmproto.SmallInfo{ParticipantID: "participant-9"},
	})
	if got != "participant-9" {
		t.Errorf("got %q", got)
	}
}

func TestAvatarHexColourNormalises(t *testing.T) {
	cases := map[string]string{
		"1a73e8":  "#1a73e8",
		"#1A73E8": "#1A73E8",
		"":        "",
		"red":     "",
		"#12345":  "",
	}
	for given, want := range cases {
		if got := avatarHexColour(given); got != want {
			t.Errorf("avatarHexColour(%q): got %q, want %q", given, got, want)
		}
	}
}

func TestConvertConversationSnippetIsOneLine(t *testing.T) {
	got := convertConversation(&gmproto.Conversation{
		LatestMessage: &gmproto.LatestMessage{DisplayContent: "first line\nsecond line\n\nthird"},
	})
	if want := "first line second line third"; got.Snippet != want {
		t.Errorf("got %q, want %q", got.Snippet, want)
	}
}

func TestConvertMessageDescribesAnImage(t *testing.T) {
	got := convertMessage(&gmproto.Message{
		MessageInfo: []*gmproto.MessageInfo{{
			Data: &gmproto.MessageInfo_MediaContent{MediaContent: &gmproto.MediaContent{
				MediaID:    "media-1",
				MediaName:  "IMG_0042.jpg",
				MimeType:   "image/jpeg",
				Size:       2048,
				Dimensions: &gmproto.Dimensions{Width: 1200, Height: 900},
			}},
		}},
	}, false, nil)

	if len(got.Media) != 1 {
		t.Fatalf("got %d attachments, want 1", len(got.Media))
	}
	media := got.Media[0]
	if media.ID != "media-1" || media.Kind != "image" || media.Name != "IMG_0042.jpg" {
		t.Errorf("got %+v", media)
	}
	if media.Width != 1200 || media.Height != 900 || media.Size != 2048 {
		t.Errorf("dimensions: got %+v", media)
	}
	if media.Path != "" {
		t.Errorf("path: got %q, want empty until it is downloaded", media.Path)
	}
}

func TestMediaKindFallsBackToTheFormatEnum(t *testing.T) {
	cases := map[gmproto.MediaFormats]string{
		gmproto.MediaFormats_IMAGE_PNG:  "image",
		gmproto.MediaFormats_VIDEO_MP4:  "video",
		gmproto.MediaFormats_AUDIO_AMR:  "audio",
		gmproto.MediaFormats_APP_PDF:    "file",
		gmproto.MediaFormats_TEXT_VCARD: "file",
	}
	for format, want := range cases {
		if got := mediaKind(&gmproto.MediaContent{Format: format}); got != want {
			t.Errorf("%v: got %q, want %q", format, got, want)
		}
	}
}

func TestMessageReactionsFoldPerEmoji(t *testing.T) {
	self := selfParticipants{"me": {}}
	got := convertMessage(&gmproto.Message{
		Reactions: []*gmproto.ReactionEntry{
			{
				Data:           &gmproto.ReactionData{Type: gmproto.EmojiType_LIKE},
				ParticipantIDs: []string{"them", "me"},
			},
			{
				Data:           &gmproto.ReactionData{Unicode: "\U0001f680", Type: gmproto.EmojiType_CUSTOM},
				ParticipantIDs: []string{"them"},
			},
			{
				Data:           &gmproto.ReactionData{Type: gmproto.EmojiType_REACTION_TYPE_UNSPECIFIED},
				ParticipantIDs: []string{"them"},
			},
		},
	}, false, self).Reactions

	if len(got) != 2 {
		t.Fatalf("got %d reactions, want the two with an emoji: %+v", len(got), got)
	}
	if got[0].Emoji != "\U0001f44d" || got[0].Count != 2 || !got[0].Mine {
		t.Errorf("first: got %+v", got[0])
	}
	if got[1].Emoji != "\U0001f680" || got[1].Count != 1 || got[1].Mine {
		t.Errorf("second: got %+v", got[1])
	}
}

func TestConvertMessageCarriesTheMessageItAnswers(t *testing.T) {
	got := convertMessage(&gmproto.Message{
		MessageID:    "msg-2",
		ReplyMessage: &gmproto.ReplyMessage{MessageID: "msg-1"},
	}, false, nil)

	if got.ReplyTo != "msg-1" {
		t.Errorf("got %q, want the message this one replies to", got.ReplyTo)
	}
}

func TestConvertMessageLeavesReplyToEmptyForAPlainMessage(t *testing.T) {
	got := convertMessage(&gmproto.Message{MessageID: "msg-1"}, false, nil)

	if got.ReplyTo != "" {
		t.Errorf("got %q, want nothing for a message that answers nothing", got.ReplyTo)
	}
}

func TestReplyPayloadNamesTheMessageOrIsAbsent(t *testing.T) {
	if payload := replyPayload("msg-1"); payload.GetMessageID() != "msg-1" {
		t.Errorf("got %+v, want the message named", payload)
	}
	if payload := replyPayload(""); payload != nil {
		t.Errorf("got %+v, want nothing sent for a message that answers nothing", payload)
	}
}

// typingThread is a group whose participants cover what a typing notice has to
// be resolved against: this account, a saved contact, and the same number
// recorded twice with only the visible record carrying a name.
func typingThread() *gmproto.Conversation {
	return &gmproto.Conversation{
		ConversationID: "conv-1",
		Participants: []*gmproto.Participant{
			{IsMe: true, IsVisible: true, FullName: "Me", ID: &gmproto.SmallInfo{Number: "+14125550100"}},
			{IsVisible: true, FullName: "Ada Lovelace", ID: &gmproto.SmallInfo{Number: "+14125550188", ParticipantID: "11|+14125550188"}},
			{ID: &gmproto.SmallInfo{Number: "+14125550199", ParticipantID: "12|hidden"}},
			{IsVisible: true, FullName: "Grace Hopper", ID: &gmproto.SmallInfo{Number: "412-555-0199", ParticipantID: "12|+14125550199"}},
		},
	}
}

func TestTypingFromNamesTheParticipant(t *testing.T) {
	got := typingFrom(typingThread(), &gmproto.TypingData{
		ConversationID: "conv-1",
		User:           &gmproto.User{Number: "+14125550188"},
		Type:           gmproto.TypingTypes_STARTED_TYPING,
	}, nil)

	if got == nil {
		t.Fatal("got nothing, want a typing notice")
	}
	if got.Sender != "Ada Lovelace" {
		t.Errorf("sender: got %q, want the participant's name", got.Sender)
	}
	if got.Participant != "11|+14125550188" {
		t.Errorf("participant: got %q, want the thread's own id for them", got.Participant)
	}
	if !got.Active {
		t.Error("expected a start to say somebody is typing")
	}
	if got.Account != accountGoogle {
		t.Errorf("account: got %q, want %q", got.Account, accountGoogle)
	}
}

func TestTypingFromMatchesANumberWrittenAnotherWay(t *testing.T) {
	got := typingFrom(typingThread(), &gmproto.TypingData{
		ConversationID: "conv-1",
		User:           &gmproto.User{Number: "+1 (412) 555-0199"},
		Type:           gmproto.TypingTypes_STARTED_TYPING,
	}, nil)

	if got == nil {
		t.Fatal("got nothing, want a typing notice")
	}
	if got.Sender != "Grace Hopper" {
		t.Errorf("sender: got %q, want the visible record's name", got.Sender)
	}
	if got.Participant != "12|+14125550199" {
		t.Errorf("participant: got %q, want the visible record's id", got.Participant)
	}
}

func TestTypingFromCarriesAStop(t *testing.T) {
	got := typingFrom(typingThread(), &gmproto.TypingData{
		ConversationID: "conv-1",
		User:           &gmproto.User{Number: "+14125550188"},
		Type:           gmproto.TypingTypes_STOPPED_TYPING,
	}, nil)

	if got == nil {
		t.Fatal("got nothing, want a typing notice")
	}
	if got.Active {
		t.Error("expected a stop to say nobody is typing")
	}
}

func TestTypingFromIgnoresThisAccount(t *testing.T) {
	got := typingFrom(typingThread(), &gmproto.TypingData{
		ConversationID: "conv-1",
		User:           &gmproto.User{Number: "+14125550100"},
		Type:           gmproto.TypingTypes_STARTED_TYPING,
	}, nil)

	if got != nil {
		t.Errorf("got %+v, want our own typing dropped", got)
	}
}

func TestTypingFromIgnoresAThreadTheDaemonHasNotRead(t *testing.T) {
	got := typingFrom(nil, &gmproto.TypingData{
		ConversationID: "conv-9",
		User:           &gmproto.User{Number: "+14125550188"},
		Type:           gmproto.TypingTypes_STARTED_TYPING,
	}, nil)

	if got != nil {
		t.Errorf("got %+v, want nothing without the thread that says who is who", got)
	}
}

func TestTypingFromKeysSomebodyTheThreadDoesNotListByNumber(t *testing.T) {
	got := typingFrom(typingThread(), &gmproto.TypingData{
		ConversationID: "conv-1",
		User:           &gmproto.User{Number: "+14125559999"},
		Type:           gmproto.TypingTypes_STARTED_TYPING,
	}, nil)

	if got == nil {
		t.Fatal("got nothing, want a typing notice keyed by the bare number")
	}
	if got.Participant != "+14125559999" {
		t.Errorf("participant: got %q, want the bare number", got.Participant)
	}
	if got.Sender != "" {
		t.Errorf("sender: got %q, want no name for a number the thread does not list", got.Sender)
	}
}

func TestTypingFromIgnoresANoticeNamingNobody(t *testing.T) {
	got := typingFrom(typingThread(), &gmproto.TypingData{
		ConversationID: "conv-1",
		Type:           gmproto.TypingTypes_STARTED_TYPING,
	}, nil)

	if got != nil {
		t.Errorf("got %+v, want nothing for a notice with neither a participant nor a number", got)
	}
}

func TestParticipantByNumberIgnoresANumberTooShortToIdentifyAnyone(t *testing.T) {
	for _, number := range []string{"", "555", "12345"} {
		if got := participantByNumber(typingThread(), number); got != nil {
			t.Errorf("participantByNumber(%q): got %+v, want nobody", number, got)
		}
	}
}

func TestParticipantByNumberFallsBackToAnInvisibleRecord(t *testing.T) {
	hidden := &gmproto.Conversation{
		ConversationID: "conv-2",
		Participants: []*gmproto.Participant{
			{ID: &gmproto.SmallInfo{Number: "+14125550177", ParticipantID: "13|hidden"}},
		},
	}

	got := participantByNumber(hidden, "+14125550177")
	if got.GetID().GetParticipantID() != "13|hidden" {
		t.Errorf("got %+v, want the invisible record when no visible one matches", got)
	}
}

func TestTypingFromIgnoresANoticeWithNoThread(t *testing.T) {
	got := typingFrom(typingThread(), &gmproto.TypingData{
		User: &gmproto.User{Number: "+14125550188"},
		Type: gmproto.TypingTypes_STARTED_TYPING,
	}, nil)

	if got != nil {
		t.Errorf("got %+v, want nothing for a notice naming no thread", got)
	}
}

// Google does not always set its own "is me" flag, which is why isOutgoing
// falls back to the SIM participants for a message. A typing notice reads the
// same pair, so our own typing is dropped either way.
func TestTypingFromIgnoresThisAccountByItsSIMParticipant(t *testing.T) {
	thread := &gmproto.Conversation{
		ConversationID: "conv-1",
		Participants: []*gmproto.Participant{
			{IsVisible: true, FullName: "Me", ID: &gmproto.SmallInfo{Number: "+14125550100", ParticipantID: "11|+14125550100"}},
		},
	}
	self := selfParticipants{"11|+14125550100": {}}

	got := typingFrom(thread, &gmproto.TypingData{
		ConversationID: "conv-1",
		User:           &gmproto.User{Number: "+14125550100"},
		Type:           gmproto.TypingTypes_STARTED_TYPING,
	}, self)

	if got != nil {
		t.Errorf("got %+v, want our own typing dropped on the SIM participant alone", got)
	}
}

// The cached read the conversation lookup was refactored onto, through the
// lookup itself: a thread already held is answered without a client to fetch
// with, which is what makes it safe on libgm's event goroutine.
func TestConversationAnswersACachedThreadWithoutTheNetwork(t *testing.T) {
	bridge := typingBridge(NewHub(), typingThread())

	got, err := bridge.conversation(context.Background(), "conv-1")
	if err != nil {
		t.Fatalf("got %v, want the cached thread", err)
	}
	if got.GetConversationID() != "conv-1" {
		t.Errorf("got %+v, want the cached thread", got)
	}
}
