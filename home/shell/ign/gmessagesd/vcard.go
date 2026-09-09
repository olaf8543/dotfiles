package main

import (
	"bufio"
	"encoding/base64"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"strings"
)

// Contact photos from a local vCard export.
//
// Google relays a photo only for a contact whose photo the phone holds, which
// on a real account is a small minority of threads. An export from
// contacts.google.com carries the rest, so the daemon reads it once on the way
// up and a thread whose participant's number matches a card shows that card's
// photo.
//
// The export Google hands out is vCard 2.1: CRLF lines, and a photo as
// `PHOTO;ENCODING=BASE64;JPEG:` whose base64 is folded onto continuation lines
// that begin with a space and ends at an empty line.

// numberDigitsForKey is how many trailing digits of a number are matched on.
// Enough to tell two contacts apart, and short enough that a card written
// without a country code still matches the number Google reports with one.
const numberDigitsForKey = 10

// vcardProperty is one unfolded line of a vCard.
// Example: {Name: "PHOTO", Params: "ENCODING=BASE64;JPEG", Value: "/9j/4AAQ"}.
type vcardProperty struct {
	Name   string
	Params string
	Value  string
}

// vcardContact is one card's photo and the numbers it can be reached on.
type vcardContact struct {
	// Numbers are as the card writes them, unnormalised.
	// Example: ["+14125550188", "412-555-0189"].
	Numbers []string
	Photo   []byte
}

// numberKey names a phone by its dialable number rather than by participant
// id, which is what a vCard photo and a typing notice can both be matched on.
// A number with too few digits to identify anyone answers "".
// Example: numberKey("+1 (412) 555-0188") == "tel:4125550188".
func numberKey(number string) string {
	digits := digitsOf(number)
	if len(digits) < 7 {
		return ""
	}
	if len(digits) > numberDigitsForKey {
		digits = digits[len(digits)-numberDigitsForKey:]
	}
	return "tel:" + digits
}

func digitsOf(value string) string {
	var digits strings.Builder
	for _, char := range value {
		if char >= '0' && char <= '9' {
			digits.WriteRune(char)
		}
	}
	return digits.String()
}

// LoadVCardPhotos caches every photo in a vCard export under each number the
// card carries, and returns how many cards had one. A file that is not there
// is not an error: the panel keeps whatever the relay gives it.
func (s *avatarStore) LoadVCardPhotos(path string) (int, error) {
	file, err := os.Open(path)
	if errors.Is(err, fs.ErrNotExist) {
		return 0, nil
	}
	if err != nil {
		return 0, fmt.Errorf("open vCard export: %w", err)
	}
	defer file.Close()

	loaded := 0
	for _, contact := range readVCards(file) {
		if s.rememberContactPhoto(contact) {
			loaded++
		}
	}
	return loaded, nil
}

// rememberContactPhoto caches one card's photo under every number it lists,
// and reports whether it landed.
func (s *avatarStore) rememberContactPhoto(contact vcardContact) bool {
	keys := make([]string, 0, len(contact.Numbers))
	for _, number := range contact.Numbers {
		if key := numberKey(number); key != "" {
			keys = append(keys, key)
		}
	}
	if len(keys) == 0 {
		return false
	}
	path := s.Store(keys[0], contact.Photo)
	if path == "" {
		return false
	}
	for _, key := range keys[1:] {
		s.remember(key, path)
	}
	return true
}

// PathForNumber is the vCard photo for a dialable number, "" when the export
// has none for it.
func (s *avatarStore) PathForNumber(number string) string {
	key := numberKey(number)
	if key == "" {
		return ""
	}
	path, _ := s.Path(key)
	return path
}

// readVCards returns the cards that carry both a photo and a number, which are
// the only ones a thread can be matched to.
func readVCards(source io.Reader) []vcardContact {
	var contacts []vcardContact
	var current vcardContact
	for _, property := range readVCardProperties(source) {
		switch property.Name {
		case "BEGIN":
			current = vcardContact{}
		case "END":
			if len(current.Photo) > 0 && len(current.Numbers) > 0 {
				contacts = append(contacts, current)
			}
		case "TEL":
			if number := dialableNumber(property); number != "" {
				current.Numbers = append(current.Numbers, number)
			}
		case "PHOTO":
			current.Photo = decodeVCardPhoto(property.Value)
		}
	}
	return contacts
}

// dialableNumber is a TEL value that is a number, and "" for one that is not.
//
// An export carries labels encoded in place of a number -- a carrier's card
// writes `TEL;X-CUSTOM(...ENCODING=QUOTED-PRINTABLE...)` -- and those are not
// numbers to match a thread on.
func dialableNumber(property vcardProperty) string {
	if strings.Contains(strings.ToUpper(property.Params), "QUOTED-PRINTABLE") {
		return ""
	}
	if numberKey(property.Value) == "" {
		return ""
	}
	return property.Value
}

// decodeVCardPhoto decodes a folded base64 photo value, and returns nothing
// for one that does not decode.
func decodeVCardPhoto(value string) []byte {
	packed := strings.Map(dropWhitespace, value)
	data, err := base64.StdEncoding.WithPadding(base64.NoPadding).DecodeString(strings.TrimRight(packed, "="))
	if err != nil {
		return nil
	}
	return data
}

func dropWhitespace(char rune) rune {
	if char == ' ' || char == '\t' || char == '\r' || char == '\n' {
		return -1
	}
	return char
}

// readVCardProperties unfolds the export into one property per line it
// declares.
//
// Folding in 2.1 is a leading space on the continuation line, so a property is
// only finished by the next line that starts a new one. A line with no name is
// a quoted-printable tail rather than a property, and is dropped.
func readVCardProperties(source io.Reader) []vcardProperty {
	var properties []vcardProperty
	var folded strings.Builder
	var current vcardProperty
	started := false

	finish := func() {
		if !started {
			return
		}
		current.Value = folded.String()
		properties = append(properties, current)
		started = false
	}

	lines := bufio.NewScanner(source)
	lines.Buffer(make([]byte, 0, 64*1024), maxVCardLineBytes)
	for lines.Scan() {
		line := strings.TrimRight(lines.Text(), "\r")
		if continuation, isFolded := vcardContinuation(line); isFolded {
			if started {
				folded.WriteString(continuation)
			}
			continue
		}
		finish()
		name, params, value, isProperty := splitVCardLine(line)
		if !isProperty {
			continue
		}
		current = vcardProperty{Name: name, Params: params}
		folded.Reset()
		folded.WriteString(value)
		started = true
	}
	finish()
	return properties
}

// maxVCardLineBytes caps one folded line. Google's export wraps at 75
// characters, so anything near this is a malformed file rather than a photo.
const maxVCardLineBytes = 1024 * 1024

func vcardContinuation(line string) (string, bool) {
	if strings.HasPrefix(line, " ") || strings.HasPrefix(line, "\t") {
		return line[1:], true
	}
	return "", false
}

// splitVCardLine cuts `NAME;PARAMS:VALUE` into its three parts. A line with no
// colon is not a property.
func splitVCardLine(line string) (name, params, value string, ok bool) {
	head, value, found := strings.Cut(line, ":")
	if !found {
		return "", "", "", false
	}
	name, params, _ = strings.Cut(head, ";")
	name = strings.ToUpper(strings.TrimSpace(name))
	if name == "" {
		return "", "", "", false
	}
	return name, params, value, true
}
