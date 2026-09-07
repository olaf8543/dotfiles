package main

import (
	"context"
	"errors"
	"fmt"
	"maps"
	"os"
	"text/tabwriter"

	"github.com/rs/zerolog"

	"go.mau.fi/mautrix-gmessages/pkg/libgm"
)

// maxAccountIndex bounds the probe. Google numbers the accounts of a browser
// session from zero in sign-in order, and a session with more than this many
// is vanishingly rare.
const maxAccountIndex = 9

// accountProbe is what one account index turned out to be.
type accountProbe struct {
	Index   int
	Email   string
	Devices int
	Err     error
}

// runAccounts reports which Google account each account index reaches and
// which of them has a phone registered.
//
// One cookie set covers every account a browser is signed into, and the index
// is the only thing that picks between them, so a phone paired to anything but
// the default account is invisible until the right index is known.
func runAccounts(log zerolog.Logger, args []string) error {
	_, paste, err := pairingFlags("accounts", args)
	if err != nil {
		return err
	}
	cookies, err := gatherCookies(paste)
	if err != nil {
		return err
	}
	probes := probeAccounts(cookies, log)
	if len(probes) == 0 {
		return fmt.Errorf("no account was reachable with these cookies; they may have expired")
	}
	reportAccounts(probes)
	return nil
}

// probeAccounts walks the indices until one of them is not an account. Google
// numbers them contiguously, so the first gap is the end of the list.
func probeAccounts(cookies map[string]string, log zerolog.Logger) []accountProbe {
	var probes []accountProbe
	for index := 0; index <= maxAccountIndex; index++ {
		probe := probeAccount(cookies, index, log)
		if probe.Email == "" {
			break
		}
		probes = append(probes, probe)
	}
	return probes
}

// probeAccount asks one index who it is and whether it has a phone. Each index
// gets its own auth data, so a probe cannot carry a previous account's tokens.
func probeAccount(cookies map[string]string, index int, log zerolog.Logger) accountProbe {
	ctx, cancel := context.WithTimeout(context.Background(), requestTimeout)
	defer cancel()

	auth := libgm.NewAuthData()
	auth.SetCookies(maps.Clone(cookies))
	auth.AuthUser = index
	client := libgm.NewClient(auth, nil, log.With().Str("component", "libgm").Int("authuser", index).Logger())
	defer client.Disconnect()

	if err := client.FetchConfig(ctx); err != nil {
		return accountProbe{Index: index, Err: err}
	}
	probe := accountProbe{Index: index, Email: client.Config.GetDeviceInfo().GetEmail()}
	devices, err := client.CountPairedDevices(ctx)
	if errors.Is(err, libgm.ErrNoDevicesFound) {
		return probe
	} else if err != nil {
		probe.Err = err
		return probe
	}
	probe.Devices = devices
	return probe
}

func reportAccounts(probes []accountProbe) {
	fmt.Fprintf(os.Stderr, "\nAccounts these cookies reach:\n\n")
	table := tabwriter.NewWriter(os.Stderr, 0, 0, 2, ' ', 0)
	for _, probe := range probes {
		fmt.Fprintf(table, "  %d\t%s\t%s\n", probe.Index, probe.Email, describeDevices(probe))
	}
	_ = table.Flush()

	pairable := firstPairableAccount(probes)
	if pairable == nil {
		fmt.Fprint(os.Stderr, noPairableAccountHelp)
		return
	}
	fmt.Fprintf(os.Stderr, "\nPair the account with a phone:\n\n    gmessagesd login --authuser %d\n", pairable.Index)
}

func describeDevices(probe accountProbe) string {
	if probe.Err != nil {
		return fmt.Sprintf("could not be checked: %v", probe.Err)
	}
	if probe.Devices == 0 {
		return "no phone registered"
	}
	if probe.Devices == 1 {
		return "1 phone registered"
	}
	return fmt.Sprintf("%d phones registered", probe.Devices)
}

func firstPairableAccount(probes []accountProbe) *accountProbe {
	for i := range probes {
		if probes[i].Devices > 0 {
			return &probes[i]
		}
	}
	return nil
}

const noPairableAccountHelp = `
None of these accounts has a phone registered with Google, so account-linked
pairing has nothing to pair with. On the phone, open Google Messages, tap the
profile circle above the conversation list, and check that Device pairing is
set up for one of the accounts listed above.
`
