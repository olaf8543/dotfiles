--- Config lookup shared by the markdownlint-cli2 linter and formatter.
local M = {}

-- Fallback markdownlint config (every style rule off), used only when the file
-- has no project-local markdownlint config of its own.
local fallback_config = vim.fn.stdpath("config") .. "/.markdownlint.yaml"

local config_names = {
	".markdownlint.jsonc",
	".markdownlint.json",
	".markdownlint.yaml",
	".markdownlint.yml",
	".markdownlint.cjs",
	".markdownlint.mjs",
	".markdownlint-cli2.jsonc",
	".markdownlint-cli2.yaml",
	".markdownlint-cli2.cjs",
	".markdownlint-cli2.mjs",
}

--- Nearest project config walking up from `path`, else the fallback. Passed
--- explicitly because markdownlint-cli2 reads the buffer from stdin and would
--- otherwise resolve its config against the cwd, not the file.
---@param path string?
---@return string
function M.config_for(path)
	if path == nil or path == "" then
		path = vim.uv.cwd()
	end
	return vim.fs.find(config_names, { path = path, upward = true })[1] or fallback_config
end

--- First formatter in `names` that conform can run on `bufnr`.
---@param bufnr integer
---@param names string[]
---@return string?
function M.first_available(bufnr, names)
	local conform = require("conform")
	for _, name in ipairs(names) do
		if conform.get_formatter_info(name, bufnr).available then
			return name
		end
	end
end

return M
