-- A zoxide jump picker drawn inside yazi: a centered input, with the matching
-- directories listed in a box underneath it. Typing filters the list with
-- zoxide's own keyword matching, the same as `z foo bar` in the shell, so it
-- needs no fzf and works in any terminal or multiplexer.
--
-- Wiring, in ~/.config/yazi:
--   init.lua     require("zoxide-popup"):setup(), which adds the list box to
--                yazi's modal layer.
--   keymap.toml  `z` runs `plugin zoxide-popup`. Up/Down, Ctrl-p/Ctrl-n and
--                Esc in the [input] layer run this plugin with prev, next and
--                escape. While the picker is closed those keys go back to what
--                yazi's input normally does with them.

local MAX_WIDTH = 90
local MAX_ROWS = 14
local INPUT_HEIGHT = 3
local BORDER = 2

local HOME = os.getenv("HOME") or ""

local function tilde(path)
	if HOME ~= "" and path:sub(1, #HOME) == HOME then
		return "~" .. path:sub(#HOME + 1)
	end
	return path
end

-- Where the input and the list go on a screen of `area`. The input's x uses
-- the same integer math as yazi's "top-center" origin, so the two line up.
local function layout(area)
	local width = math.min(MAX_WIDTH, area.w - 4)
	local rows = math.max(1, math.min(MAX_ROWS, area.h - INPUT_HEIGHT - BORDER - 2))
	local top = math.max(0, (area.h - INPUT_HEIGHT - rows - BORDER) // 2)
	local x = math.max(0, area.w // 2 - width // 2)
	return {
		width = width,
		input_y = top,
		list = { x = area.x + x, y = area.y + top + INPUT_HEIGHT, w = width, h = rows + BORDER },
	}
end

-- Main-thread state, shared by the list box and every entry call.

local open_picker = ya.sync(function(st)
	st.open = true
	st.items = {}
	st.cursor = 1
	st.offset = 0
	ui.render()
	local at = layout(st.area)
	return { cwd = tostring(cx.active.current.cwd), width = at.width, input_y = at.input_y }
end)

local set_items = ya.sync(function(st, items)
	st.items = items
	st.cursor = 1
	st.offset = 0
	ui.render()
end)

local close_picker = ya.sync(function(st)
	local chosen = st.items[st.cursor]
	st.open = false
	st.items = {}
	ui.render()
	return chosen
end)

-- Returns false when the picker is closed, so the caller can pass the key on.
local move_cursor = ya.sync(function(st, step)
	if not st.open then
		return false
	end
	local count = #st.items
	if count > 0 then
		st.cursor = (st.cursor - 1 + step) % count + 1
		local rows = st.rows or MAX_ROWS
		if st.cursor <= st.offset then
			st.offset = st.cursor - 1
		elseif st.cursor > st.offset + rows then
			st.offset = st.cursor - rows
		end
	end
	ui.render()
	return true
end)

local is_open = ya.sync(function(st) return st.open == true end)

-- zoxide's matching: every word must appear in order, the last one in the
-- final path component. Best score first.
local function query(cwd, text)
	local args = { "query", "--list", "--exclude", cwd, "--" }
	for word in text:gmatch("%S+") do
		args[#args + 1] = word
	end
	local output = Command("zoxide"):arg(args):stdout(Command.PIPED):stderr(Command.NULL):output()
	local items = {}
	if output then
		for line in output.stdout:gmatch("[^\n]+") do
			items[#items + 1] = line
		end
	end
	return items
end

local function run_picker()
	local opened = open_picker()
	local cwd = opened.cwd

	set_items(query(cwd, ""))

	local input = ya.input {
		title = "Jump to directory (zoxide)",
		pos = { "top-center", y = opened.input_y, w = opened.width },
		realtime = true,
		debounce = 0.05,
	}

	while true do
		local value, event = input:recv()
		if event == 3 then
			set_items(query(cwd, value or ""))
		else
			local chosen = close_picker()
			if event == 1 and chosen then
				ya.emit("cd", { chosen, raw = true })
			end
			return
		end
	end
end

-- Keys bound in the [input] layer. When the picker is closed they do what the
-- default [input] keymap does with them.
local PASSTHROUGH = {
	prev = { "input:recall", { -1 } },
	next = { "input:recall", { 1 } },
	escape = { "input:escape", {} },
}

local function handle_key(key)
	if key == "escape" then
		if is_open() then
			ya.emit("input:close", {})
			return
		end
	elseif move_cursor(key == "prev" and -1 or 1) then
		return
	end
	local fallback = PASSTHROUGH[key]
	ya.emit(fallback[1], fallback[2])
end

local function setup(st)
	st.area = ui.Rect { x = 0, y = 0, w = 80, h = 24 }

	local Picker = { _id = "zoxide-popup" }

	function Picker:new(area)
		st.area = area
		return setmetatable({ _area = area }, { __index = self })
	end

	function Picker:reflow() return {} end

	function Picker:redraw()
		if not st.open then
			return {}
		end

		local box = ui.Rect(layout(self._area).list)
		local rows = box.h - BORDER
		st.rows = rows

		local lines = {}
		for i = st.offset + 1, math.min(#st.items, st.offset + rows) do
			local text = ui.truncate(tilde(st.items[i]), { max = box.w - 4, rtl = true })
			local style = i == st.cursor and th.pick.active or th.pick.inactive
			lines[#lines + 1] = ui.Line(" " .. text):style(style)
		end
		if #lines == 0 then
			lines[1] = ui.Line(" no matches"):style(th.pick.inactive)
		end

		local count = string.format(" %d/%d ", #st.items == 0 and 0 or st.cursor, #st.items)
		return {
			ui.Clear(box),
			ui.Border(ui.Edge.ALL)
				:area(box)
				:type(ui.Border.ROUNDED)
				:style(th.pick.border)
				:title(ui.Line(count):align(ui.Align.RIGHT)),
			ui.List(lines):area(box:pad(ui.Pad(1, 1, 1, 1))),
		}
	end

	Modal:children_add(Picker, 10)
end

return {
	setup = setup,
	entry = function(_, job)
		local key = job.args[1]
		if key then
			handle_key(key)
		elseif not is_open() then
			run_picker()
		end
	end,
}
