# nvim

A near copy of [craftzdog's config](https://github.com/craftzdog/dotfiles/tree/master/dot_config/nvim).
It runs on Neovim 0.12's built-in `vim.pack`, with no lazy.nvim and no LazyVim.

Where it differs from his:

- The colorscheme follows Omarchy. `lua/owen/utils/omarchy.lua` reads
  `~/.local/state/omarchy/current/theme/neovim.lua`, installs the plugin it
  names, and re-reads it whenever `omarchy theme set` swaps the theme.
  `:OmarchyTheme` reapplies it by hand.
- yazi.nvim instead of oil.
- bufferline.nvim across the top instead of his tab-only tabline.
- My own keybindings win wherever I already had one. See `KEYBINDINGS.md`.
- No copilot. obsidian.nvim comes over from my old config.
- Go, Python, C, Dart, Docker and friends get LSPs and formatters on top of his
  web stack. `bin/golangci-lint-shim.sh` picks golangci-lint v1 or v2 per repo.

Plugins are pinned in `nvim-pack-lock.json`. `<leader>ll` opens the update
review. `:write` there applies it.

Layout:

```text
init.lua
after/lsp/          per-server overrides for vim.lsp.config
lua/owen/config/    options, keymaps, autocmds, commands
lua/owen/plugins/   vim.pack.add() list and each plugin's setup
lua/owen/utils/     theme loader, lualine parts, lazygit glue
```
