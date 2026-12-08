local function gh(x)
	return "https://github.com/" .. x
end

-- Build steps. Registered before vim.pack.add() so they also run on the first
-- install, not only on later updates.
vim.api.nvim_create_autocmd("PackChanged", {
	callback = function(ev)
		local name, kind, path = ev.data.spec.name, ev.data.kind, ev.data.path
		if kind ~= "install" and kind ~= "update" then
			return
		end
		if name == "nvim-treesitter" then
			vim.schedule(function()
				pcall(vim.cmd, "TSUpdate")
			end)
		end
	end,
})

vim.pack.add({
	-- UI
	{ src = gh("nvim-mini/mini.icons") },
	{ src = gh("folke/snacks.nvim") },
	{ src = gh("nvim-lualine/lualine.nvim") },
	{ src = gh("akinsho/bufferline.nvim") },
	{ src = gh("b0o/incline.nvim") },
	{ src = gh("esmuellert/codediff.nvim") },
	{ src = gh("rachartier/tiny-cmdline.nvim") },
	{ src = gh("folke/which-key.nvim") },
	-- Editor
	{ src = gh("stevearc/conform.nvim") },
	{ src = gh("mfussenegger/nvim-lint") },
	{ src = gh("nvim-treesitter/nvim-treesitter") },
	-- Only for its textobjects.scm queries, which mini.ai's f, c and o read.
	-- main matches nvim-treesitter's own branch.
	{ src = gh("nvim-treesitter/nvim-treesitter-textobjects"), version = "main" },
	{ src = gh("mks-h/treesitter-autoinstall.nvim") },
	{ src = gh("nvim-mini/mini.pairs") },
	{ src = gh("nvim-mini/mini.ai") },
	{ src = gh("craftzdog/mini.diff"), version = "feat/grouping" },
	{ src = gh("saghen/blink.cmp"), version = vim.version.range("^1") },
	{ src = gh("folke/todo-comments.nvim") },
	{ src = gh("lewis6991/gitsigns.nvim") },
	{ src = gh("linrongbin16/gitlinker.nvim") },
	{ src = gh("brenoprata10/nvim-highlight-colors") },
	{ src = gh("kylechui/nvim-surround") },
	{ src = gh("uga-rosa/ccc.nvim") },
	-- LSP
	{ src = gh("neovim/nvim-lspconfig") },
	{ src = gh("mason-org/mason.nvim") },
	{ src = gh("WhoIsSethDaniel/mason-tool-installer.nvim") },
	-- Util
	{ src = gh("nvim-lua/plenary.nvim") },
	{ src = gh("mikavilpas/yazi.nvim"), version = vim.version.range("*") },
	{ src = gh("obsidian-nvim/obsidian.nvim"), version = vim.version.range("*") },
	{ src = gh("MeanderingProgrammer/render-markdown.nvim") },
})

require("owen.plugins.ui")
require("owen.plugins.treesitter")
require("owen.plugins.editor")
require("owen.plugins.lsp")
require("owen.plugins.util")
require("owen.plugins.obsidian")
require("owen.plugins.keymaps")
