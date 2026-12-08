# Manual steps

`./dots install` restores every file, package and wiring decision. It cannot
restore a credential. This is the list of what a person still has to do, roughly
in the order it stops hurting.

## Before anything: get the repo onto the machine

```bash
sudo pacman -S --needed git rsync jq
git clone <your-remote> ~/dotfiles
cd ~/dotfiles && ./dots install
```

## Per-machine, deliberately not tracked

- **Monitors.** `~/.config/hypr/monitors.lua` and `~/.config/caelestia/monitors`
  live inside linked trees but are gitignored, so a fresh clone does not carry
  them and the new machine keeps whatever Omarchy detected for its own displays.
  Adjust by hand if the defaults are wrong.
- **Groups.** `./dots install 60` adds them, but they only take effect after a
  full log out and back in.
- **Initramfs.** If step 60 rebuilt it, reboot.

## Sign-ins

| What              | How                                                             |
| ----------------- | --------------------------------------------------------------- |
| SSH keys          | Copy `~/.ssh` across by hand, or generate and re-register       |
| GitHub CLI        | `gh auth login`                                                 |
| Google Cloud      | `gcloud auth login` and `gcloud auth application-default login` |
| Balena            | `balena login`                                                  |
| Linear            | Put the API token back in `~/.config/linear-api`                |
| Claude / agents   | `claude` prompts on first run; other agents likewise            |
| Browsers          | Sign in to Zen, Chromium, Brave as needed                       |
| Vesktop / Discord | Sign in; the omarchy palette is applied by the theme hook       |
| Strawberry        | Point it at the music library                                   |
| YouTube Music     | Sign in                                                         |

## Google Workspace: calendar and tasks

The omarchy calendar panel and the shell's calendar tab both read through the
`gws` CLI, whose profile lives in `~/.config/gws-omarchy-calendar/`. That
directory holds a client secret and an encrypted credential, so it is excluded
from this repo on purpose.

- Re-run the `gws` auth flow for that profile, or copy the directory across from
  the old machine over a trusted path.
- `~/.config/omarchy/calendar-sync.json` (tracked) already points at the
  profile; nothing else to configure.

## Google Messages panel

The messages panel talks to `gmessagesd`, built by `./dots install 40`. Pairing
is account-linked, not QR-based:

```bash
~/shell/ign/gmessagesd/gmessagesd login --authuser 5
```

An emoji is printed; tap the matching one in Google Messages on the phone. The
daemon reads Google cookies out of the default profile of a Firefox-family
browser, so **be signed in to Google in Zen/Firefox first**. The session lands
in `~/.local/state/gmessagesd/session.json` — a credential, written `0600`, and
never copied by this repo.

Full detail, including the `--paste` fallback and how cookie rotation is
handled: `~/shell/ign_gmessages-widget.md`.

## Google Tasks board

The tasks panel (SUPER+R) drives the Rust `gtasks` binary, which is built from a
separate repo rather than installed from a package:

```bash
git clone <gtasks-remote> ~/Projects/gtasks
cargo install --path ~/Projects/gtasks
```

`~/.cargo/bin/gtasks` must shadow the older Python `gtasks` on PATH.
`~/shell/services/Tasks.qml` names that path outright; `GTASKS_BIN` overrides
it. The first run walks the Google auth flow.

## Finishing touches

- **Theme.** `omarchy theme set <name>`. `caroline-skyline` is not tracked -- it
  is a git checkout with ~90 MB of wallpaper, so `./dots install 25` clones it
  from the remote recorded in `packages/vendored-git-origins.txt`.
- **Profile picture.** `~/.face` is tracked and linked, so the dashboard user
  card is already covered.
- **Weather.** Set `services.weatherLocation` in
  `~/.config/caelestia/shell.json` if auto-location does not resolve.
- **herdr plugins.** `tab-picker` and `zoxide-jump` are tracked and linked, but
  herdr's registry, `~/.config/herdr/plugins.json`, is not: it records absolute
  paths and herdr rewrites it. Register each one once with
  `herdr plugin link ~/.config/herdr/plugins/<name>`, then check them with
  `herdr plugin list`. Until `zoxide-jump` is registered, yazi's `z` opens its
  built-in full-screen zoxide picker instead of the popup.
- **Fingerprint.** `omarchy setup security fingerprint`.
- **Hibernation.** Off by default and broken out of the box on this hardware.
  `./system/optional/hibernate-resume-order.sh` fixes it; read the header first.

## Then check the work

```bash
./dots doctor
```
