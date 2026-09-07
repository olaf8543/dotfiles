package main

import (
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
