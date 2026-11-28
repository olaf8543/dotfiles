-- Completion
---@module 'blink.cmp'
---@type blink.cmp.Config
require("blink.cmp").setup({
	snippets = {
		preset = "default",
	},
	completion = {
		accept = {
			-- experimental auto-brackets support
			auto_brackets = {
				enabled = true,
			},
		},
		menu = {
			border = "none",
			draw = {
				treesitter = { "lsp" },
			},
		},
		documentation = {
			auto_show = true,
			auto_show_delay_ms = 200,
		},
		ghost_text = {
			-- TODO: Specify AI completion
			enabled = vim.g.ai_cmp,
		},
	},

	-- sources = {
	--   -- adding any nvim-cmp sources here will enable them
	--   -- with blink.compat
	--   compat = {},
	--   default = { "lsp", "path", "snippets", "buffer" },
	-- },

	cmdline = {
		enabled = true,
		keymap = {
			preset = "cmdline",
			["<Right>"] = false,
			["<Left>"] = false,
		},
		completion = {
			list = { selection = { preselect = false } },
			menu = {
				auto_show = function(ctx)
					return vim.fn.getcmdtype() == ":"
				end,
			},
			ghost_text = { enabled = true },
		},
	},

	keymap = {
		preset = "default",
		["<C-f>"] = { "select_and_accept" },
	},

	appearance = {
		kind_icons = Owen.icons.kinds,
	},
})

require("mini.pairs").setup({
	modes = { insert = true, command = true, terminal = false },
})

require("mini.diff").setup({
	view = {
		-- show whole reference part above whole buffer part, as in `git diff`
		overlay_style = "hunk",
	},
	mappings = {
		-- same keymaps as codediff.nvim
		goto_next = "]c",
		goto_prev = "[c",
	},
})
-- Comments
require("todo-comments").setup()

-- Git integration
require("gitsigns").setup()
require("gitlinker").setup()

-- Formatting
local oxfmtFormatter = { "oxfmt", "prettierd", "prettier", stop_after_first = true }
local markdownlint = require("owen.utils.markdownlint")

require("conform").setup({
	default_format_opts = {
		timeout_ms = 3000,
		async = false,
		quiet = false,
		lsp_format = "fallback",
	},
	formatters_by_ft = {
		javascript = oxfmtFormatter,
		typescript = oxfmtFormatter,
		javascriptreact = oxfmtFormatter,
		typescriptreact = oxfmtFormatter,
		json = oxfmtFormatter,
		css = oxfmtFormatter,
		html = oxfmtFormatter,
		yaml = oxfmtFormatter,
		less = oxfmtFormatter,
		scss = oxfmtFormatter,
		-- markdownlint-cli2 runs last, with the same config the linter uses,
		-- so it cannot "fix" rules the linter was told to ignore.
		markdown = function(bufnr)
			local formatters = { "markdownlint-cli2" }
			local first = markdownlint.first_available(bufnr, oxfmtFormatter)
			if first then
				table.insert(formatters, 1, first)
			end
			return formatters
		end,
		["markdown.mdx"] = oxfmtFormatter,
		lua = { "stylua" },
		sh = { "shfmt" },
		fish = { "fish_indent" },
		go = { "goimports", "gofumpt" },
		python = { "black" },
		c = { "clang_format" },
		cpp = { "clang_format" },
		sql = { "sqlfluff" },
	},
	formatters = {
		oxfmt = {
			-- Treat oxfmt as available only when the project has an oxfmt config
			-- (.oxfmtrc.json / .oxfmtrc.jsonc). Without it, oxfmt is skipped and the
			-- formatter list falls back to prettier.
			require_cwd = true,
		},
		clang_format = {
			prepend_args = { "--style", "{ IndentWidth: 4, UseTab: Never}" },
		},
		["markdownlint-cli2"] = {
			args = function(_, ctx)
				return { "--config", markdownlint.config_for(ctx.filename), "--fix", "$FILENAME" }
			end,
		},
	},
	format_on_save = function(bufnr)
		if vim.b[bufnr].disable_autoformat then
			return
		end
		return {
			timeout_ms = 500,
			lsp_fallback = true,
		}
	end,
})

-- Linting
local lint = require("lint")
lint.linters_by_ft = {
	go = { "golangcilint" },
	markdown = { "markdownlint-cli2" },
	dockerfile = { "hadolint" },
}
--- Overrides fields of a built-in linter. Some nvim-lint linters are tables and
--- some are functions returning one, so wrap either in a function.
local function override_linter(name, fields)
	local base = lint.linters[name]
	lint.linters[name] = function()
		local linter = type(base) == "function" and base() or base
		return vim.tbl_extend("force", linter, fields)
	end
end
-- Mason ships golangci-lint v2, but several Go repos still pin the v1 binary
-- and a v1-format .golangci.yml, which v2 refuses to load (exit code 3). The
-- shim picks the binary that matches whichever config the buffer sits under.
override_linter("golangcilint", { cmd = vim.fn.stdpath("config") .. "/bin/golangci-lint-shim.sh" })
override_linter("markdownlint-cli2", {
	args = {
		"--config",
		function()
			return markdownlint.config_for(vim.api.nvim_buf_get_name(0))
		end,
		"-",
	},
})
vim.api.nvim_create_autocmd({ "BufWritePost", "BufReadPost", "InsertLeave" }, {
	group = vim.api.nvim_create_augroup("Lint", { clear = true }),
	callback = function()
		lint.try_lint()
	end,
})

-- Surround (ys / ds / cs)
require("nvim-surround").setup({})

-- Color picker
require("ccc").setup()

-- Rendered headings, lists and checkboxes in markdown buffers
require("render-markdown").setup({
	file_types = { "markdown" },
})

-- Colors
vim.lsp.document_color.enable(false)
require("nvim-highlight-colors").setup({
	render = "background",
	enable_hex = true,
	enable_short_hex = true,
	enable_rgb = true,
	enable_hsl = true,
	enable_hsl_without_function = true,
	enable_ansi = true,
	enable_var_usage = true,
	enable_tailwind = false,
})
