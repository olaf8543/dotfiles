-- Esc in normal mode. yazi's own `escape` ends visual mode by turning the
-- highlighted range into a selection, so the rows stay highlighted until a
-- second Esc. In visual mode this ends it and drops the selection in one
-- press. Anywhere else it is the plain `escape`: cancel find, then filter,
-- then clear the selection, then cancel search.

local in_visual_mode = ya.sync(function() return not cx.active.mode.is_normal end)

return {
	entry = function()
		if in_visual_mode() then
			ya.emit("escape", { visual = true })
			ya.emit("escape", { select = true })
		else
			ya.emit("escape", {})
		end
	end,
}
