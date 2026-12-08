# dotfiles

This machine's desktop, in a form that can be put back. An Omarchy install with
a patched [caelestia](https://github.com/caelestia-dots/shell) Quickshell
running beside `omarchy-shell`.

Two commands do the work.

```bash
./dots pull      # this machine  ->  the repo
./dots install   # the repo      ->  this machine
```

`manifest.txt` says what is tracked and how. Each entry is one of two modes:

- **`link`** is a symlink at `~/<path>` pointing into `home/<path>` here. Your
  edit is in the repo the moment you save it, with no capture step. Use it for
  everything only you edit: `~/shell`, `~/.config/hypr`, `~/.config/omarchy`,
  `~/.config/caelestia`, the terminals, the shells, nvim, `~/.gitconfig`.
- **`copy`** means `./dots pull` copies live to repo and `./dots install` copies
  repo to live. Use it everywhere a program also writes: the Qt and GTK files
  `omarchy-qt-theme` regenerates on every theme switch, app configs that rewrite
  themselves, `~/.local/bin` (which also holds binaries this repo does not own).

Link what you edit, copy what something else writes. A symlink into a public
repo drags an application's churn along with it, and whatever it happens to
write.

## Day to day

Edit a linked path and it is already here. QML in `~/shell`,
`~/.config/hypr/bindings.lua`, `shell.json`. Commit when you like:

```bash
git add -A && git commit -m "..."
```

Touch a copy-mode path and it needs capturing:

```bash
./dots status    # which tracked paths drifted, and which are not linked yet
./dots diff .config/qt6ct
./dots pull      # capture the drift
```

Started caring about a file the repo does not know about? Add a line to
`manifest.txt`, with a mode, and run `./dots pull`. If you made it a link, run
`./dots install 30` after. An untracked file is a file the next machine will not
have.

## Fresh machine, or a fresh Omarchy

```bash
sudo pacman -S --needed git rsync jq
git clone <your-remote> ~/dotfiles
cd ~/dotfiles
./dots install
./dots doctor
```

Then work through `docs/MANUAL.md`, the credentials and sign-ins no script can
restore.

## What install does

Steps run in order, and each one is re-runnable. `./dots install 40` runs just
that step.

| Step                 | What it does                                                         |
| -------------------- | -------------------------------------------------------------------- |
| `00-prereqs`         | rsync, jq, git, base-devel, cmake, ninja, go                         |
| `10-packages`        | Repo, AUR and flatpak packages from `packages/`                      |
| `20-quickshell-pin`  | Forces Arch `quickshell` >= 0.3.1 and removes `quickshell-git`       |
| `25-vendored-clones` | Re-clones omarchy themes and plugins from their recorded remotes     |
| `30-files`           | Symlinks the `link` paths, copies the `copy` paths, backing up first |
| `40-build`           | Builds the Caelestia QML plugin and the `gmessagesd` daemon          |
| `45-toolchains`      | uv and mise, then the mise tools, uv tools and global npm packages   |
| `50-omarchy-wiring`  | Hides the omarchy bar, applies the theme, restarts both shells       |
| `60-system`          | Root-owned `/etc` files, group membership, udev, initramfs           |

`--dry-run` works on every command and prints what it would do.

## Layout

```
dots                 the entrypoint
dots_test.sh         its smoke test, sandboxed in a temporary $HOME
manifest.txt         tracked paths, relative to $HOME
exclude.txt          rsync patterns applied in both directions
allow-large.txt      big files that belong here despite their size
lib/                 shared helpers, capture routines, doctor checks
install.d/           the numbered install steps
home/                the mirrored $HOME subtree
packages/            captured package, group and vendored-origin lists
system/              root-owned files, plus optional one-off fixes
docs/MANUAL.md       what a person still has to do by hand
agents/  scripts/    older contents of this repo, left as they were
```

## This repo is public

`github.com/olaf8543/dotfiles` is a public repository, and `./dots pull` copies
real files off a real machine. Two guards, one per mode:

- `exclude.txt` filters every rsync, so a copy-mode secret never reaches the
  repo.
- `.gitignore` is the only guard a linked path has. A linked path is never
  rsynced, so the credential physically lives in this directory and only
  `.gitignore` keeps it out of the history.

That is why the two files carry the same credential patterns and say so at the
top of each. A secret pattern added to one belongs in the other.

Adding a path to `manifest.txt` means reading what is actually in it first, and
preferring `copy` when you are unsure.

## Three things worth knowing before you touch this

**`quickshell-git` is a trap.** Despite the name it is 0.3.0.r20, older than
Arch's 0.3.1, and it strands `ext-session-lock` on every sleep, wake and DPMS: a
black screen with no password prompt, recoverable only by a hard reboot. The AUR
`caelestia-shell` package names it as a hard dependency and will try to pull it
back in on every update. Step 20 exists to undo that, and `./dots doctor` checks
it. Refuse the swap when an update offers it.

**dotbot is gone, but the symlinks are back.** Until 2026-09-06 this repo was a
dotbot symlink farm: `~/.config/hypr`, `fish`, `alacritty`, `nvim`, `yazi`,
`fastfetch`, `waybar`, `~/.gitconfig`, `~/.config/starship.toml` and
`~/.config/kanata.kbd` were symlinks into `config/`. `dots` now does the linking
itself, for a wider set of paths and with `copy` available where a symlink would
be wrong. What dotbot did for ten paths, `manifest.txt` does for all of them.

**`~/shell` is vendored, not cloned.** The tree started as a caelestia checkout
and no longer has a `.git`, so the repo carries the files verbatim and
`40-build` passes CMake the version by hand. Pulling future caelestia changes
means diffing against upstream yourself. There is no merge path set up.

## What is deliberately not tracked

- Credentials of every kind. See `exclude.txt`. Nothing matched there can reach
  the repo even by accident.
- Monitor layout. `~/.config/hypr/monitors.lua` and
  `~/.config/caelestia/monitors` sit inside linked trees, so they are real files
  right here, just gitignored. Each machine keeps its own and never commits it.
- Build output, caches, and the `*.bak.<timestamp>` files this machine has
  accumulated.
- herdr's runtime state. Two logs, two sockets, `session.json`,
  `release-notes.json` and the `plugins.json` registry all sit in the same
  directory as the config, so `manifest.txt` links the three hand-edited paths
  under `~/.config/herdr` rather than the directory around them.
  `docs/MANUAL.md` says how to register the tab-picker plugin again.
- tuicr's theme. `~/.config/tuicr/themes/` is rewritten from the Omarchy
  palette on every theme switch. The generator is
  `~/.local/bin/omarchy-tuicr-theme`, which is tracked; its output is
  gitignored, and `./dots install 50` renders it.
- `~/Projects/gtasks`, the Rust CLI behind the tasks panel. It is its own repo;
  `docs/MANUAL.md` says how to get it back.

`./dots pull` warns whenever a file over 4 MB lands in the repo, which is almost
always a binary that belongs to a package manager instead.

## Background

`~/shell/ign_caelestia-omarchy.md` is the running record of how this setup came
to be: which shell owns what, every patch and why, the known gaps, and a full
rollback procedure. Read it before changing the split between the two shells.
