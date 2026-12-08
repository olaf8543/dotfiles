-- Previews images as colored half-block text from chafa, the same blocky look
-- spf and viu give. yazi's built-in image drawing goes through kitty or sixel
-- graphics, which herdr garbles, or through ueberzugpp, which opens a separate
-- window. Colored text works in any terminal or multiplexer.
--
-- render() and peek_as_text() are also used by pixel-media, pixel-pdf and
-- pixel-font, which wrap previewers that would otherwise draw through yazi.

local M = {}

-- Renders the image at `path` into `area`. Returns a text widget and the rect
-- it fills, or nil and an error message.
function M.render(path, area)
	local output, err = Command("chafa")
		:arg({
			"--format=symbols",
			-- Upper and lower half blocks only: two square pixels per cell.
			"--symbols=vhalf",
			"--colors=full",
			"--animate=off",
			"--polite=on",
			"--probe=off",
			"--relative=off",
			"--passthrough=none",
			"--view-size=" .. area.w .. "x" .. area.h,
			tostring(path),
		})
		:stdout(Command.PIPED)
		:stderr(Command.PIPED)
		:output()

	if not output then
		return nil, "Could not start chafa: " .. tostring(err)
	end
	if not output.status.success then
		return nil, "chafa failed: " .. output.stderr
	end

	local _, rows = output.stdout:gsub("\n", "")
	local filled = ui.Rect { x = area.x, y = area.y, w = area.w, h = math.min(area.h, math.max(1, rows)) }
	return ui.Text.parse(output.stdout):area(filled), filled
end

-- The built-in preloaders still run for images, and leave a downscaled copy in
-- yazi's cache (converted to JPEG for svg, avif, heic and jxl). chafa decodes
-- that far faster than a full-size original, so prefer it when it exists.
local function image_to_render(job)
	local cache = ya.file_cache(job)
	if cache and fs.cha(cache) then
		return cache
	end
	return Url(job.file.path)
end

-- Runs `previewer:peek(job)` with every image it draws turned into chafa text.
-- The previewer is a built-in or vendored plugin, so rather than edit it, this
-- swaps out the two ya functions it draws with for the length of the call:
--   ya.image_show      renders the image with chafa and remembers the widget.
--   ya.preview_widget  adds that widget to whatever the previewer sends.
-- When chafa fails the previewer gets nil back, as if no image were drawn, and
-- the preview shows only its text, or nothing.
function M:peek_as_text(previewer, job)
	local art = nil

	ya.image_show = function(url, area)
		local widget, filled = M.render(url, area)
		if not widget then
			return nil
		end
		art = widget
		return filled
	end

	local send_widgets = ya.preview_widget
	ya.preview_widget = function(target, widgets)
		if art then
			if type(widgets) ~= "table" then
				widgets = { widgets }
			end
			table.insert(widgets, 1, art)
		end
		return send_widgets(target, widgets)
	end

	local ok, err = pcall(previewer.peek, previewer, job)

	-- Assigning nil drops the override and brings back yazi's own function.
	ya.image_show = nil
	ya.preview_widget = nil

	if not ok then
		require("empty").msg(job, "Preview failed: " .. tostring(err))
	end
end

function M:peek(job)
	local widget, err = M.render(image_to_render(job), job.area)
	if not widget then
		return require("empty").msg(job, err)
	end
	ya.preview_widget(job, widget)
end

function M:seek() end

return M
