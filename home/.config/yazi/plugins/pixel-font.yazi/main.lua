-- yazi's built-in font previewer, with its sample sheet drawn as chafa
-- half-block text (see pixel-image.yazi) instead of in a ueberzugpp window.
-- At half-block resolution only the larger sample lines stay readable.

local pixel = require("pixel-image")
local font = require("font")

local M = {}

function M:peek(job) pixel:peek_as_text(font, job) end

function M:seek() end

return M
