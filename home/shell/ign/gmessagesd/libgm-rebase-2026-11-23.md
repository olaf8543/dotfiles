# libgm rebase, v0.2608.0 to upstream main cdbe4a46c3

The fork moved 110 upstream commits, from v0.2608.0 to `main` at `cdbe4a46c3`
(2026-11-23, after v0.2611.0). I replayed the local patch as a git commit and
rebased it, so git flagged every hunk that collided with upstream. Nothing in
this directory is tracked, and backups of the old fork and binary are in the
session scratchpad until the machine reboots.

## Hunks in the fork

| File | Type | Upstream intention | Local intention | Resolved | Notes |
| --- | --- | --- | --- | --- | --- |
| `pkg/libgm/client.go` imports | Auto | adds `maps`, `exhttp` | adds `strconv` | yes | both kept |
| `pkg/libgm/client.go` `AuthData` | Auto | adds `DestPhoneID`, `MarshalJSON` taking the cookie lock | `AuthUser` field | yes | comment intact |
| `pkg/libgm/client.go` `AddCookiesToRequest` | Auto | unchanged | `X-Goog-AuthUser` header | yes | comment intact |
| `pkg/libgm/client.go` `CopyForRepair` | Manual (new) | new, copies cookies and phone id for a re-pair | none before | yes | now copies `AuthUser` too, or a re-pair lands on account 0 |
| `pkg/libgm/pair_google.go` device lookup | Conflict | split the lookup out as `getGaiaPrimaryDevices` (unsorted, no zero check) | split it out as `findPrimaryDevices` | yes | took upstream's; local `findPrimaryDevices` dropped |
| `pkg/libgm/pair_google.go` `CountPairedDevices` | Conflict | none | probe for `accounts` | yes | rebuilt on `getGaiaPrimaryDevices`; still returns `ErrNoDevicesFound` on zero, which `accounts.go` tests for; nil-client check added to match upstream |
| `pkg/libgm/pair_google.go` `StartGaiaPairing` | Conflict | `bgCtx` param, re-pair filter on `DestPhoneID`, phone-inactive error | call `findPrimaryDevices` | yes | upstream's body untouched |

## Daemon changes the new API forced

| File | Change |
| --- | --- |
| `session.go` | `newClient` and `httpSettings`: `NewClient` now takes HTTP settings; these are the timeouts libgm used to hard-code (dial 10s, TLS 10s, headers 20s, overall 2 min) |
| `session.go` | `saveSession` no longer takes the cookie read lock: upstream's `MarshalJSON` takes it, and a nested read lock deadlocks behind a waiting writer |
| `bridge.go`, `reauth.go` | `Connect` takes a context; `longPollContext` gives it a never-cancelled one carrying the logger, as upstream's bridge does |
| `bridge.go` | `ListConversations` takes a request struct, same count and folder |
| `media.go`, `bridge.go` | `UploadMedia` takes the send's context; `DownloadMedia` streams, and `downloadAll` reads it whole under no caller's context so a shared download is not cut short |
| `media_test.go` | fake downloader follows the new signature |
| `pair_qr.go` | `StartLogin` takes a context |
| `accounts.go`, `main.go` | client construction through `newClient` |

## Daemon changes I chose

| File | Change |
| --- | --- |
| `bridge.go` | upstream's new `ErrPairingPermissionDenied` (the phone refusing request after request) marks the session unpaired and says to run `login`, instead of trying to heal cookies |
| `main.go` | `login` failing with `CLIENT_ATTESTATION_*` explains the beta-build cause |

## Checks

- `go build`, `go vet`, `go test -race ./...` pass.
- The new binary is running in the live shell on the existing pairing.
