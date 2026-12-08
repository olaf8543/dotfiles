-- yazi's built-in PDF previewer, with the page drawn as chafa half-block text
-- (see pixel-image.yazi). The built-in one draws through yazi's image drawing,
-- which under Alacritty is ueberzugpp: a separate Hyprland window that takes
-- focus away from yazi. J and K still step through pages.

local pixel = require("pixel-image")
local pdf = require("pdf")

local M = {}

function M:peek(job) pixel:peek_as_text(pdf, job) end

function M:seek(job) pdf.seek(pdf, job) end

return M
