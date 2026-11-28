--- Follows the Omarchy theme without lazy.nvim.
---
--- `omarchy theme set` writes the theme's neovim.lua into the state dir below.
--- That file is a lazy.nvim spec: one entry for the colorscheme plugin (repo,
--- branch, opts, maybe a config function) and one `LazyVim/LazyVim` entry
--- naming the colorscheme. lazy.nvim used to pick up the change because it
--- watched its spec files. Here this module reads the spec itself, installs the
--- plugin with vim.pack, runs its setup, and watches the state dir to do it
--- again on every theme switch.
local M = {}

local STATE_DIR = vim.fn.expand("~/.local/state/omarchy/current")
local THEME_FILE = STATE_DIR .. "/theme/neovim.lua"
local FALLBACK_COLORSCHEME = "habamax"

--- Plugin dirs the current theme put on the runtimepath.
---@type string[]
local active_paths = {}
--- Contents of the neovim.lua last applied, to skip switches that only changed
--- the wallpaper.
local applied_source = nil
local watcher = nil

---@param msg string
---@param level? integer
local function notify(msg, level)
	vim.notify(msg, level or vim.log.levels.WARN, { title = "omarchy theme" })
end

--- Flattens a lazy.nvim spec into the colorscheme name and the plugin specs it
--- needs, dependencies first.
---@param spec table
---@return string? colorscheme, table[] plugins
local function parse(spec)
	local colorscheme, plugins = nil, {}

	local function visit(entry)
		if type(entry) == "string" then
			entry = { entry }
		end
		if type(entry) ~= "table" then
			return
		end
		if type(entry[1]) == "table" then
			for _, nested in ipairs(entry) do
				visit(nested)
			end
			return
		end
		if type(entry[1]) ~= "string" or entry.enabled == false then
			return
		end
		if entry[1] == "LazyVim/LazyVim" then
			colorscheme = entry.opts and entry.opts.colorscheme or colorscheme
			return
		end
		for _, dependency in ipairs(entry.dependencies or {}) do
			visit(dependency)
		end
		table.insert(plugins, entry)
	end

	visit(spec)
	return colorscheme, plugins
end

--- vim.pack keys plugins by directory name and ignores a second add() of the
--- same name in one session. Themes reuse names with different sources or
--- branches (omacom/aether.nvim@v3 and bjarneo/aether.nvim@v2 are both
--- "aether"), so the name here carries the repo and branch.
---@param entry table
---@return vim.pack.Spec
local function pack_spec(entry)
	local repo = entry[1]
	local src = repo:match("^%a+://") and repo or ("https://github.com/" .. repo)
	local version = entry.branch or entry.tag or entry.commit
	local name = "omarchy-theme-" .. repo:gsub("^%a+://[^/]+/", ""):gsub("[/:]", "-")
	if version then
		name = name .. "@" .. version
	end
	return { src = src, name = name, version = version }
end

---@param name string
---@return string
local function normalize(name)
	return name:lower():gsub("^n?vim%-", ""):gsub("[%.%-]neovim$", ""):gsub("[%.%-]n?vim$", ""):gsub("[^%w]", "")
end

--- The Lua module setup() lives in. Same guess lazy.nvim makes: the module
--- under lua/ whose name matches the plugin name, or the only one there.
---@param entry table
---@param path string
---@return string?
local function main_module(entry, path)
	if entry.main then
		return entry.main
	end
	local wanted = normalize(entry.name or entry[1]:match("[^/]+$"))
	local modules = {}
	if vim.fn.isdirectory(path .. "/lua") == 0 then
		return nil
	end
	for file in vim.fs.dir(path .. "/lua") do
		local module = file:gsub("%.lua$", "")
		if normalize(module) == wanted then
			return module
		end
		table.insert(modules, module)
	end
	if #modules == 1 then
		return modules[1]
	end
end

--- Drops every module a plugin dir provides from package.loaded, so the next
--- require() rereads it and setup() runs against fresh opts.
---@param path string
local function unload_modules(path)
	local lua_dir = path .. "/lua"
	if vim.fn.isdirectory(lua_dir) == 0 then
		return
	end
	for file, kind in vim.fs.dir(lua_dir, { depth = 10 }) do
		if kind == "file" and file:match("%.lua$") then
			local module = file:gsub("%.lua$", ""):gsub("/init$", ""):gsub("/", ".")
			package.loaded[module] = nil
		end
	end
end

---@param entry table
---@param path string
local function run_setup(entry, path)
	local opts = entry.opts
	if type(opts) == "function" then
		opts = opts(entry, {})
	end

	if type(entry.config) == "function" then
		entry.config(entry, opts or {})
		return
	end
	if opts == nil and entry.config ~= true then
		return
	end

	local module = main_module(entry, path)
	local ok, plugin = pcall(require, module or "")
	if ok and type(plugin) == "table" and type(plugin.setup) == "function" then
		plugin.setup(opts or {})
	else
		notify(("no setup() found for %s"):format(entry[1]))
	end
end

---@param colorscheme string
local function set_colorscheme(colorscheme)
	local ok, err = pcall(vim.cmd.colorscheme, colorscheme)
	if not ok then
		notify(("colorscheme %s failed, using %s:\n%s"):format(colorscheme, FALLBACK_COLORSCHEME, err))
		vim.cmd.colorscheme(FALLBACK_COLORSCHEME)
	end
end

--- Reads the current Omarchy theme and applies it.
---@param opts? { force?: boolean } reapply even when neovim.lua is unchanged
function M.apply(opts)
	opts = opts or {}

	local file = io.open(THEME_FILE, "r")
	if not file then
		set_colorscheme(FALLBACK_COLORSCHEME)
		return
	end
	local source = file:read("*a")
	file:close()

	if source == applied_source and not opts.force then
		return
	end

	local chunk, load_err = load(source, "@" .. THEME_FILE)
	local ok, spec = pcall(chunk or error, load_err)
	if not ok or type(spec) ~= "table" then
		notify(("could not read %s:\n%s"):format(THEME_FILE, spec))
		set_colorscheme(FALLBACK_COLORSCHEME)
		return
	end

	local colorscheme, entries = parse(spec)
	if not colorscheme then
		notify(THEME_FILE .. " names no colorscheme")
		return
	end

	local specs = vim.tbl_map(pack_spec, entries)
	vim.pack.add(specs, { confirm = false })

	-- Swap the runtimepath over to the new theme's plugins. Old ones come off
	-- it, so two plugins that both ship lua/aether cannot shadow each other.
	local new_paths = {}
	for _, pack in
		ipairs(vim.pack.get(vim.tbl_map(function(s)
			return s.name
		end, specs)))
	do
		new_paths[pack.spec.name] = pack.path
	end
	for _, path in ipairs(active_paths) do
		unload_modules(path)
		if not vim.tbl_contains(vim.tbl_values(new_paths), path) then
			vim.opt.runtimepath:remove(path)
		end
	end
	active_paths = {}

	for i, entry in ipairs(entries) do
		local path = new_paths[specs[i].name]
		if path then
			if not vim.tbl_contains(vim.opt.runtimepath:get(), path) then
				vim.cmd((vim.v.vim_did_enter == 1 and "packadd " or "packadd! ") .. specs[i].name)
			end
			table.insert(active_paths, path)
			local setup_ok, setup_err = pcall(run_setup, entry, path)
			if not setup_ok then
				notify(("setup for %s failed:\n%s"):format(entry[1], setup_err))
			end
		end
	end

	set_colorscheme(colorscheme)
	applied_source = source
end

--- Clears the old theme's highlights, then applies the current one.
function M.reload()
	vim.cmd("highlight clear")
	if vim.g.syntax_on then
		vim.cmd("syntax reset")
	end
	-- Light themes flip this back themselves.
	vim.o.background = "dark"
	M.apply({ force = true })
end

--- Watches the Omarchy state dir. `omarchy theme set` swaps the whole theme dir
--- in with rm + mv and then writes theme.name, so a change to either entry
--- means a new theme.
function M.watch()
	if watcher or vim.fn.isdirectory(STATE_DIR) == 0 then
		return
	end
	local debounce = assert(vim.uv.new_timer())
	watcher = assert(vim.uv.new_fs_event())
	watcher:start(STATE_DIR, {}, function(err, filename)
		if err or (filename ~= "theme" and filename ~= "theme.name") then
			return
		end
		debounce:stop()
		debounce:start(
			200,
			0,
			vim.schedule_wrap(function()
				local file = io.open(THEME_FILE, "r")
				local source = file and file:read("*a")
				if file then
					file:close()
				end
				if source and source ~= applied_source then
					M.reload()
				end
			end)
		)
	end)
end

return M
