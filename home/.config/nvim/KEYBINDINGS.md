# Neovim keybindings

Leader is `<Space>`. The layout is craftzdog's, with my own bindings kept
wherever I already had one. Pause after any prefix (`<leader>`, `;`, `s`, `g`,
`[`, `]`, `z`) and which-key lists what comes next.

## Editing

| Key                  | Mode | Action                                      |
| -------------------- | ---- | ------------------------------------------- |
| `jj`                 | i    | Exit insert mode                            |
| `<C-a>`              | i    | Append `;` and exit insert mode             |
| `<C-j>`              | i    | Append `;` and open a new line              |
| `J`                  | n    | Join lines, cursor stays put                |
| `<C-d>` / `<C-u>`    | n    | Half-page scroll, cursor centred            |
| `n` / `N`            | n    | Next / previous match, centred              |
| `Q`                  | n    | Nothing (Ex mode off)                       |
| `x`                  | n    | Delete char without yanking                 |
| `<leader>v`          | x    | Paste over selection without yanking it     |
| `<leader>d` / `D`    | n, v | Delete without yanking                      |
| `<leader>c` / `C`    | n, v | Change without yanking                      |
| `<leader>p` / `P`    | n, v | Paste the last yank (register 0)            |
| `<leader>y`          | n, v | Yank to system clipboard                    |
| `<leader>Y`          | n    | Yank line to system clipboard               |
| `<leader>yf`         | n    | Yank relative path with line number         |
| `<leader>yp`         | n    | Yank absolute path with line number         |
| `<leader>cc`         | v    | Copy selection as a fenced Markdown block   |
| `<leader>.r`         | n    | Replace word under cursor in whole file     |
| `gce`                | n    | Add a comment at end of line                |
| `+` / `-`            | n    | Increment / decrement                       |
| `dw`                 | n    | Delete word backwards                       |
| `<C-a>`              | n    | Select all                                  |
| `<C-c>`              | n, i | Color picker                                |
| `ys` / `ds` / `cs`   | n    | Add / delete / change surround              |
| `ib` / `ab`          | o, x | Inside / around any bracket (mini.ai)       |
| `iq` / `aq`          | o, x | Inside / around any quote (mini.ai)         |
| `ia` / `iu` / `it`   | o, x | Argument / function call / tag (mini.ai)    |
| `if` / `ic` / `io`   | o, x | Function / class / block or loop (mini.ai)  |
| `id` / `ie` / `ig`   | o, x | Digits / camelCase part / file (mini.ai)    |

## Windows, tabs, buffers

| Key                     | Action                                    |
| ----------------------- | ----------------------------------------- |
| `ss` / `sv`             | Split / vertical split                    |
| `sh` `sj` `sk` `sl`     | Move to window                            |
| `te`                    | New tab                                   |
| `<Tab>` / `<S-Tab>`     | Next / previous tab                       |
| `<C-m>`                 | Jump forward (what `<C-i>` used to do)    |
| `H` / `L`               | Previous / next buffer in the bufferline  |
| `<leader>j`             | Pick a buffer by its bufferline letter    |
| `<leader>bd`            | Pick a buffer to close by its letter      |
| `\\`                    | Buffer picker, jumping to its window      |

## Finding things

| Key           | Action                         |
| ------------- | ------------------------------ |
| `<leader>ff`  | Find files                     |
| `<leader>fg`  | Grep the repo (ripgrep)        |
| `<leader>n`   | Notification history           |
| `;;`          | Resume last picker             |
| `;e`          | Diagnostics                    |
| `;c`          | LSP incoming calls             |
| `;h`          | Git diff hunks                 |

## Files (yazi)

| Key          | Action                                |
| ------------ | ------------------------------------- |
| `<leader>e`  | yazi at the current file              |
| `<leader>E`  | yazi in nvim's working directory      |
| `<C-Up>`     | Resume the last yazi session          |
| `<F1>`       | Help, inside yazi                     |

## LSP and code

| Key                 | Action                                     |
| ------------------- | ------------------------------------------ |
| `gd`                | Go to definition                           |
| `gD`                | Go to declaration                          |
| `gy`                | Go to type definition                      |
| `gr`                | References                                 |
| `gI`                | Source definition (TS) or implementation   |
| `K` / `gK`          | Hover / signature help                     |
| `<C-k>`             | Signature help (insert mode)               |
| `<C-j>`             | Next diagnostic                            |
| `]]` / `[[`         | Next / previous reference                  |
| `<leader>ca`        | Code action                                |
| `<leader>cr`        | Rename symbol                              |
| `<leader>cR`        | Rename file                                |
| `<leader>cl`        | LSP info                                   |
| `;f`                | Format                                     |
| `<leader>i`         | Toggle inlay hints                         |
| `:ToggleFormatter`  | Turn format-on-save off for this buffer    |

Completion uses blink's default preset: `<C-y>` or `<C-f>` accepts, `<C-n>` and
`<C-p>` move, `<C-e>` closes.

## Git

| Key           | Action                               |
| ------------- | ------------------------------------ |
| `<leader>lg`  | Lazygit at the git root              |
| `<leader>lG`  | Lazygit in the cwd                   |
| `;g`          | Lazygit                              |
| `<leader>gb`  | Blame line                           |
| `<leader>gB`  | Blame buffer                         |
| `<leader>go`  | Open file as of the blamed commit    |
| `<leader>gs`  | Stage or unstage the buffer          |
| `<leader>gh`  | Stage hunk                           |
| `<leader>gd`  | Toggle diff overlay                  |
| `]c` / `[c`   | Next / previous hunk                 |
| `<leader>dv`  | CodeDiff                             |
| `<leader>dh`  | File history, this file              |
| `<leader>dH`  | File history, whole repo             |

## Plugins

| Key           | Action                                         |
| ------------- | ---------------------------------------------- |
| `<leader>ll`  | Review plugin updates (`vim.pack.update()`)    |

## Obsidian (`<leader>o`)

Anywhere:

| Key           | Action          |
| ------------- | --------------- |
| `<leader>oo`  | Find note       |
| `<leader>os`  | Grep vault      |
| `<leader>on`  | New note        |
| `<leader>ow`  | Switch vault    |

Inside a vault note, `<leader>ff`, `<leader>fg`, `<leader><space>`, `<leader>sg`
and `<leader>sw` search the vault instead of the project, and these appear:

| Key           | Mode | Action                   |
| ------------- | ---- | ------------------------ |
| `<leader>ob`  | n    | Backlinks                |
| `<leader>ol`  | n    | Links in note            |
| `<leader>ot`  | n    | Tags                     |
| `<leader>or`  | n    | Rename note              |
| `<leader>oT`  | n    | Insert template          |
| `<leader>op`  | n    | Paste image              |
| `<leader>oc`  | n    | Toggle checkbox          |
| `<leader>oO`  | n    | Open in the Obsidian app |
| `<leader>ok`  | x    | Link to existing note    |
| `<leader>oK`  | x    | Link to new note         |
| `<leader>oe`  | x    | Extract to new note      |
