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

--- The `g` text object: the whole buffer, so `yag` yanks the file. `ig` skips
--- blank lines at the top and bottom. Linewise, so a put lands as whole lines.
---@param ai_type "a"|"i"
local function whole_buffer(ai_type)
	local first, last = 1, vim.fn.line("$")
	if ai_type == "i" then
		first, last = vim.fn.nextnonblank(first), vim.fn.prevnonblank(last)
		if first == 0 then
			-- An all-blank buffer has nothing inside it.
			return { from = { line = 1, col = 1 } }
		end
	end
	local last_col = math.max(vim.fn.getline(last):len(), 1)
	return { from = { line = first, col = 1 }, to = { line = last, col = last_col }, vis_mode = "V" }
end

-- Text objects: cib, diq, daa and friends. n_lines matches LazyVim, so a
-- pair 500 lines away still counts. The custom set is LazyVim's. f, c and o
-- read the textobjects.scm queries that nvim-treesitter-textobjects ships.
local ai = require("mini.ai")
ai.setup({
	n_lines = 500,
	custom_textobjects = {
		o = ai.gen_spec.treesitter({
			a = { "@block.outer", "@conditional.outer", "@loop.outer" },
			i = { "@block.inner", "@conditional.inner", "@loop.inner" },
		}),
		f = ai.gen_spec.treesitter({ a = "@function.outer", i = "@function.inner" }),
		c = ai.gen_spec.treesitter({ a = "@class.outer", i = "@class.inner" }),
		t = { "<([%p%w]-)%f[^<%w][^<>]->.-</%1>", "^<.->().*()</[^/]->$" },
		d = { "%f[%d]%d+" },
		-- One word of camelCase or snake_case.
		e = {
			{ "%u[%l%d]+%f[^%l%d]", "%f[%S][%l%d]+%f[^%l%d]", "%f[%P][%l%d]+%f[^%l%d]", "^[%l%d]+%f[^%l%d]" },
			"^().*()$",
		},
		g = whole_buffer,
		-- A function call, since f now means a definition. U stops the
		-- name at a dot, so in foo.bar(x) it takes bar(x) alone.
		u = ai.gen_spec.function_call(),
		U = ai.gen_spec.function_call({ name_pattern = "[%w_]" }),
	},
})

-- which-key labels for every text object, built-in and custom, under each
-- of mini.ai's prefixes: a, i, and the next/last forms an, in, al, il.
local text_objects = {
	{ " ", "whitespace" },
	{ '"', '" string' },
	{ "'", "' string" },
	{ "`", "` string" },
	{ "q", "quote `\"'" },
	{ "(", "() block" },
	{ ")", "() block with ws" },
	{ "[", "[] block" },
	{ "]", "[] block with ws" },
	{ "{", "{} block" },
	{ "}", "{} block with ws" },
	{ "<", "<> block" },
	{ ">", "<> block with ws" },
	{ "b", ")]} block" },
	{ "_", "underscore" },
	{ "?", "user prompt" },
	{ "a", "argument" },
	{ "c", "class" },
	{ "d", "digits" },
	{ "e", "camelCase / snake_case word" },
	{ "f", "function" },
	{ "g", "entire file" },
	{ "i", "indent" },
	{ "o", "block, conditional, loop" },
	{ "t", "tag" },
	{ "u", "function call" },
	{ "U", "function call, no dot" },
}
local text_object_prefixes = {
	a = "around",
	i = "inside",
	an = "around next",
	["in"] = "inside next",
	al = "around last",
	il = "inside last",
}
local text_object_spec = { mode = { "o", "x" } }
for prefix, group in pairs(text_object_prefixes) do
	table.insert(text_object_spec, { prefix, group = group })
	for _, object in ipairs(text_objects) do
		local key, desc = object[1], object[2]
		if prefix:sub(1, 1) == "i" then
			-- "with ws" only changes the around form.
			desc = desc:gsub(" with ws$", "")
		end
		table.insert(text_object_spec, { prefix .. key, desc = desc })
	end
end
require("which-key").add(text_object_spec, { notify = false })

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
