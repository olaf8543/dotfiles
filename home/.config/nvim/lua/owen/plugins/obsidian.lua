local vaults = {
	providence = vim.fn.expand("~/Documents/Providence"),
	kronorium = vim.fn.expand("~/Documents/Kronorium"),
}

-- Keymaps that only exist while the cursor is in a vault note. The find/search
-- ones shadow the global pickers: inside a vault, "find a file" means "find a
-- note", and everywhere else they keep working as usual.
local function set_note_keymaps(bufnr)
	if vim.b[bufnr].obsidian_keymaps then
		return
	end
	vim.b[bufnr].obsidian_keymaps = true

	local function map(mode, lhs, rhs, desc)
		vim.keymap.set(mode, lhs, rhs, { buffer = bufnr, desc = desc })
	end

	-- Shadowed pickers, scoped to the vault.
	map("n", "<leader>fg", "<cmd>Obsidian search<cr>", "Grep (Vault)")
	map("n", "<leader><space>", "<cmd>Obsidian quick_switch<cr>", "Find Note (Vault)")
	map("n", "<leader>ff", "<cmd>Obsidian quick_switch<cr>", "Find Note (Vault)")
	map("n", "<leader>sg", "<cmd>Obsidian search<cr>", "Grep (Vault)")
	map("n", "<leader>sw", function()
		vim.cmd("Obsidian search " .. vim.fn.expand("<cword>"))
	end, "Word Under Cursor (Vault)")

	-- Note actions.
	map("n", "<leader>ob", "<cmd>Obsidian backlinks<cr>", "Backlinks")
	map("n", "<leader>ol", "<cmd>Obsidian links<cr>", "Links in Note")
	map("n", "<leader>ot", "<cmd>Obsidian tags<cr>", "Tags")
	map("n", "<leader>or", "<cmd>Obsidian rename<cr>", "Rename Note")
	map("n", "<leader>oT", "<cmd>Obsidian template<cr>", "Insert Template")
	map("n", "<leader>op", "<cmd>Obsidian paste_img<cr>", "Paste Image")
	map("n", "<leader>oc", "<cmd>Obsidian toggle_checkbox<cr>", "Toggle Checkbox")
	map("n", "<leader>oO", "<cmd>Obsidian open<cr>", "Open in Obsidian App")

	map("x", "<leader>ok", ":Obsidian link<cr>", "Link to Existing Note")
	map("x", "<leader>oK", ":Obsidian link_new<cr>", "Link to New Note")
	map("x", "<leader>oe", ":Obsidian extract_note<cr>", "Extract to New Note")
end

local workspaces = vim.tbl_filter(function(workspace)
	return vim.fn.isdirectory(workspace.path) == 1
end, {
	{
		name = "Providence",
		path = vaults.providence,
		overrides = {
			-- The AI COPY tree duplicates most of the vault. Left in, every
			-- search and completion result shows up twice.
			file = { ignore_filters = { "AI COPY/" } },
		},
	},
	{
		name = "Kronorium",
		path = vaults.kronorium,
	},
})

-- obsidian.nvim refuses to start without a workspace, and its error would stop
-- the rest of the config from loading on a machine without the vaults synced.
if #workspaces == 0 then
	return
end

---@module 'obsidian'
---@type obsidian.config
require("obsidian").setup({
	legacy_commands = false,
	workspaces = workspaces,

	-- The vault names notes by their title, spaces and capitals intact
	-- ("Nadara Ito.md"), not by zettel ID or slug. Match that.
	note_id_func = function(title)
		if title == nil or vim.trim(title) == "" then
			return require("obsidian.builtin").zettel_id()
		end
		return (vim.trim(title):gsub("[/\\:]", "-"))
	end,

	-- New notes land next to the note you came from, which is what the
	-- Characters/Locations/Encounters layout wants.
	new_notes_location = "current_dir",

	link = {
		style = "wiki",
		format = "shortest",
		-- Mirrors alwaysUpdateLinks in the vault's app.json.
		auto_update = true,
	},

	frontmatter = {
		-- On for notes. Off under Excalidraw/, where the .md files belong to the
		-- Excalidraw plugin and rewriting their frontmatter on save is just sync
		-- churn. fname arrives vault-relative.
		enabled = function(fname)
			return fname == nil or not vim.startswith(fname, "Excalidraw/")
		end,
	},

	picker = { name = "snacks.picker" },

	daily_notes = { enabled = false },

	callbacks = {
		enter_note = function(note)
			set_note_keymaps(note.bufnr or vim.api.nvim_get_current_buf())
		end,
	},
})

-- Global, so there is a way into a vault from outside one.
vim.keymap.set("n", "<leader>oo", "<cmd>Obsidian quick_switch<cr>", { desc = "Find Note" })
vim.keymap.set("n", "<leader>os", "<cmd>Obsidian search<cr>", { desc = "Grep Vault" })
vim.keymap.set("n", "<leader>on", "<cmd>Obsidian new<cr>", { desc = "New Note" })
vim.keymap.set("n", "<leader>ow", "<cmd>Obsidian workspace<cr>", { desc = "Switch Vault" })
