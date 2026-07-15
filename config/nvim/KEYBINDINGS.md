# Neovim Keybindings

## Leader Key: `<leader>` (typically `,`)

---

### Normal Mode

| Keybinding | Action |
|------------|--------|
| `J` | Join lines (keep cursor position) |
| `<C-d>` | Scroll down (center cursor) |
| `<C-u>` | Scroll up (center cursor) |
| `n` | Next match (center cursor) |
| `N` | Previous match (center cursor) |
| `Q` | Disable Ex mode |
| `gce` | Add Comment At End Of Line |
| `<leader>d` | Delete without yanking |
| `<leader>y` | Yank to system clipboard |
| `<leader>Y` | Yank line to system clipboard |
| `<leader>v` | Paste without yanking deleted text (visual mode) |
| `<leader>l` | _(removed)_ |
| `<leader>ll` | Open Lazy.nvim manager |
| `<leader>lg` | Open Lazygit (root directory) |
| `<leader>lG` | Open Lazygit (cwd) |
| `<leader>j` | Pick a buffer (BufferLinePick) |
| `<leader>bd` | Pick and close a buffer (BufferLinePickClose) |
| `<leader>e` | Open yazi file manager at current file |
| `<leader>E` | Open yazi file manager in nvim's working directory |
| `<leader>fp` | Find plugin file |
| `<leader>co` | Organize TypeScript imports |
| `<leader>cR` | Rename TypeScript file |
| `<C-c>` | Open color picker (ccc.nvim) |
| `<C-up>` | Toggle yazi session |

---

### Insert Mode

| Keybinding | Action |
|------------|--------|
| `jj` | Exit insert mode |
| `<C-a>` | Exit insert mode, append `;` |
| `<C-j>` | Exit insert mode, append `;` + newline |
| `<leader>v` | Paste without yanking deleted text |
| `<leader>d` | Delete without yanking |
| `<leader>y` | Yank to system clipboard |
| `<leader>Y` | Yank line to system clipboard |
| `<leader>j` | Pick a buffer |
| `<C-c>` | Open color picker (ccc.nvim) |

---

### Visual Mode

| Keybinding | Action |
|------------|--------|
| `<leader>v` | Paste without yanking deleted text |
| `<leader>d` | Delete without yanking |
| `<leader>y` | Yank to system clipboard |
| `<leader>Y` | Yank line to system clipboard |
| `<leader>j` | Pick a buffer |
| `<leader>e` | Open yazi at selected file |

---

### Snacks Dashboard (pinned keys)

| Key | Action |
|-----|--------|
| `f` | Find File |
| `n` | New File |
| `g` | Find Text |
| `r` | Recent Files |
| `c` | Config |
| `s` | Restore Session |
| `x` | Lazy Extras |
| `l` | Lazy |
| `q` | Quit |
