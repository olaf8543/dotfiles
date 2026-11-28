--- Clears the background of the main highlight groups so the terminal's own
--- background and opacity show through. Was Omarchy's
--- plugin/after/transparency.lua; it runs from a ColorScheme autocmd now, so it
--- is reapplied on every theme switch.
local M = {}

local groups = {
	"Normal",
	"NormalFloat",
	"FloatBorder",
	"Pmenu",
	"Terminal",
	"EndOfBuffer",
	"FoldColumn",
	"Folded",
	"SignColumn",
	"LineNr",
	"CursorLineNr",
	"NormalNC",
	"WhichKeyFloat",
	"SnacksPickerBorder",
	"SnacksPickerTitle",
	"NotifyINFOBody",
	"NotifyERRORBody",
	"NotifyWARNBody",
	"NotifyTRACEBody",
	"NotifyDEBUGBody",
	"NotifyINFOTitle",
	"NotifyERRORTitle",
	"NotifyWARNTitle",
	"NotifyTRACETitle",
	"NotifyDEBUGTitle",
	"NotifyINFOBorder",
	"NotifyERRORBorder",
	"NotifyWARNBorder",
	"NotifyTRACEBorder",
	"NotifyDEBUGBorder",
}

function M.apply()
	for _, name in ipairs(groups) do
		local ok, hl = pcall(vim.api.nvim_get_hl, 0, { name = name, link = false })
		if ok then
			hl.bg = nil
			vim.api.nvim_set_hl(0, name, hl)
		end
	end
end

return M
