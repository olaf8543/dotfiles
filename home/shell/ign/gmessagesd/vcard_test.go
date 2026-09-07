package main

import (
	"encoding/base64"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// vcardExport writes a vCard 2.1 export shaped the way Google's is: CRLF
// lines, and a base64 photo folded onto continuation lines that start with a
// space and end at an empty line.
func vcardExport(t *testing.T, cards ...string) string {
	t.Helper()
	path := filepath.Join(t.TempDir(), "contacts.vcf")
	body := strings.ReplaceAll(strings.Join(cards, "\n"), "\n", "\r\n")
	if err := os.WriteFile(path, []byte(body), 0o600); err != nil {
		t.Fatalf("write export: %v", err)
	}
	return path
}

// foldedPhoto is a photo property with its base64 wrapped the way an export
// wraps it, terminated by the empty line 2.1 uses.
func foldedPhoto(data []byte) string {
	encoded := base64.StdEncoding.EncodeToString(data)
	var folded strings.Builder
	folded.WriteString("PHOTO;ENCODING=BASE64;JPEG:")
	for start := 0; start < len(encoded); start += 8 {
		end := min(start+8, len(encoded))
		folded.WriteString("\n " + encoded[start:end])
	}
	folded.WriteString("\n")
	return folded.String()
}

func TestNumberPhotoKeyIgnoresFormatting(t *testing.T) {
	cases := map[string]string{
		"+1 (412) 555-0188": "tel:4125550188",
		"4125550188":        "tel:4125550188",
		"+14125550188":      "tel:4125550188",
		"555-0188":          "tel:5550188",
		"123":               "",
		"":                  "",
	}
	for given, want := range cases {
		if got := numberPhotoKey(given); got != want {
			t.Errorf("numberPhotoKey(%q): got %q, want %q", given, got, want)
		}
	}
}

func TestLoadVCardPhotosCachesByEveryNumber(t *testing.T) {
	path := vcardExport(t,
		"BEGIN:VCARD",
		"VERSION:2.1",
		"N:Lovelace;Ada;;;",
		"FN:Ada Lovelace",
		"TEL;CELL:+1 412-555-0188",
		"TEL;VOICE:4125550189",
		foldedPhoto(pngPixel),
		"END:VCARD",
	)
	store := newTestAvatarStore(t)

	loaded, err := store.LoadVCardPhotos(path)
	if err != nil {
		t.Fatalf("LoadVCardPhotos: %v", err)
	}
	if loaded != 1 {
		t.Fatalf("loaded %d cards, want 1", loaded)
	}
	cached := store.PathForNumber("+14125550188")
	if cached == "" {
		t.Fatal("the card's first number has no photo")
	}
	if got := store.PathForNumber("(412) 555-0189"); got != cached {
		t.Errorf("second number: got %q, want %q", got, cached)
	}
	written, err := os.ReadFile(cached)
	if err != nil {
		t.Fatalf("read back: %v", err)
	}
	if len(written) != len(pngPixel) {
		t.Errorf("size: got %d, want %d", len(written), len(pngPixel))
	}
}

func TestLoadVCardPhotosSkipsCardsWithoutOne(t *testing.T) {
	path := vcardExport(t,
		"BEGIN:VCARD",
		"VERSION:2.1",
		"FN:No Photo",
		"TEL;CELL:+14125550190",
		"END:VCARD",
		"BEGIN:VCARD",
		"VERSION:2.1",
		"FN:No Number",
		foldedPhoto(pngPixel),
		"END:VCARD",
	)
	store := newTestAvatarStore(t)

	loaded, err := store.LoadVCardPhotos(path)
	if err != nil {
		t.Fatalf("LoadVCardPhotos: %v", err)
	}
	if loaded != 0 {
		t.Errorf("loaded %d cards, want none: a card needs both a photo and a number", loaded)
	}
	if got := store.PathForNumber("+14125550190"); got != "" {
		t.Errorf("got %q, want no photo", got)
	}
}

func TestLoadVCardPhotosIgnoresEncodedLabels(t *testing.T) {
	// A carrier's card writes its labels in place of numbers, quoted-printable
	// encoded. Matching a thread on one of those would be nonsense.
	path := vcardExport(t,
		"BEGIN:VCARD",
		"VERSION:2.1",
		"FN:AT&T Service Contacts",
		"TEL;X-CUSTOM(CHARSET=UTF-8,ENCODING=QUOTED-PRINTABLE,=43=68):611",
		foldedPhoto(pngPixel),
		"END:VCARD",
	)
	store := newTestAvatarStore(t)

	loaded, err := store.LoadVCardPhotos(path)
	if err != nil {
		t.Fatalf("LoadVCardPhotos: %v", err)
	}
	if loaded != 0 {
		t.Errorf("loaded %d cards, want none", loaded)
	}
}

func TestLoadVCardPhotosWithoutAnExport(t *testing.T) {
	store := newTestAvatarStore(t)

	loaded, err := store.LoadVCardPhotos(filepath.Join(t.TempDir(), "absent.vcf"))
	if err != nil {
		t.Errorf("a missing export is not an error: %v", err)
	}
	if loaded != 0 {
		t.Errorf("loaded %d cards, want none", loaded)
	}
}

func TestReadVCardPropertiesUnfoldsAndSplits(t *testing.T) {
	source := strings.NewReader("BEGIN:VCARD\r\nNOTE;CHARSET=UTF-8:one\r\n two\r\nnot a property\r\nEND:VCARD\r\n")

	got := readVCardProperties(source)
	if len(got) != 3 {
		t.Fatalf("got %d properties, want 3: %+v", len(got), got)
	}
	if got[1].Name != "NOTE" || got[1].Params != "CHARSET=UTF-8" || got[1].Value != "onetwo" {
		t.Errorf("folded property: got %+v", got[1])
	}
	if got[2].Name != "END" {
		t.Errorf("last property: got %+v", got[2])
	}
}

func TestDecodeVCardPhotoRejectsRubbish(t *testing.T) {
	if got := decodeVCardPhoto("!!! not base64 !!!"); got != nil {
		t.Errorf("got %d bytes, want none", len(got))
	}
}
