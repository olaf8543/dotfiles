-- File explorer
---@type YaziConfig | {}
require("yazi").setup({
	-- Open yazi instead of netrw for `nvim <dir>`. netrw itself is switched off
	-- in owen/config/options.lua.
	open_for_directories = true,
	keymaps = {
		show_help = "<f1>",
	},
})
