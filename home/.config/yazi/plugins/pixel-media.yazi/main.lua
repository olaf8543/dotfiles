-- The mediainfo previewer and preloader, with album art and video frames drawn
-- as chafa half-block text (see pixel-image.yazi) instead of through yazi's
-- image drawing, which opens a separate ueberzugpp window under Hyprland and
-- garbles in herdr.
--
-- It also puts a time limit on every program mediainfo.yazi starts. yazi lists
-- each preload as a task until its program exits, so one mediainfo or ffmpeg
-- that never finishes reading a file blocks quitting with "There are
-- unfinished tasks". Under the limit it is killed instead, and that file
-- previews with less or no metadata.

local pixel = require("pixel-image")
local mediainfo = require("mediainfo")

local M = {}

-- Programs mediainfo.yazi runs directly or through the built-in video and
-- magick plugins. Each one normally finishes in well under a second.
local LIMITED = { mediainfo = true, ffmpeg = true, ffprobe = true, identify = true, magick = true }
local LIMIT_SECONDS = "10"
-- Sent SIGKILL this long after the SIGTERM at the limit, if still running.
local KILL_AFTER_SECONDS = "2"

local unlimited_command = nil
local limited_calls = 0

local limited_command = setmetatable({}, {
	__index = function(_, key) return unlimited_command[key] end,
	__call = function(_, program)
		if LIMITED[program] then
			return unlimited_command("timeout"):arg({ "--kill-after=" .. KILL_AFTER_SECONDS, LIMIT_SECONDS, program })
		end
		return unlimited_command(program)
	end,
})

-- Calls fn with the global Command swapped for limited_command, which the
-- vendored plugins pick up because they look Command up on every call.
-- limited_calls keeps the swap in place until the last overlapping call ends.
local function with_time_limit(fn, ...)
	if limited_calls == 0 then
		unlimited_command = _G.Command
		_G.Command = limited_command
	end
	limited_calls = limited_calls + 1

	local result = table.pack(pcall(fn, ...))

	limited_calls = limited_calls - 1
	if limited_calls == 0 then
		_G.Command = unlimited_command
	end

	if not result[1] then
		error(result[2], 0)
	end
	return table.unpack(result, 2, result.n)
end

function M:peek(job)
	with_time_limit(function() pixel:peek_as_text(mediainfo, job) end)
end

function M:seek(job) mediainfo.seek(mediainfo, job) end

function M:preload(job) return with_time_limit(mediainfo.preload, mediainfo, job) end

return M
