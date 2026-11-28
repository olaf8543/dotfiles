if vim.loader then
	vim.loader.enable()
end

_G.Owen = require("owen.utils")
require("owen.config.options")
require("owen.config.keymaps")
require("owen.config.autocmds")
require("owen.config.commands")
require("owen.config.workarounds")
require("owen.plugins")
