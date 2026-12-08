require("relative-motions"):setup({ show_numbers = "relative", show_motion = true, enter_mode = "first" })

require("bookmarks"):setup({
	last_directory = { enable = false, persist = false, mode = "dir" },
	persist = "all",
	desc_format = "parent",
	file_pick_mode = "hover",
	custom_desc_input = false,
	show_keys = false,
	notify = {
		enable = false,
		timeout = 1,
		message = {
			new = "New bookmark '<key>' -> '<folder>'",
			delete = "Deleted bookmark in '<key>'",
			delete_all = "Deleted all bookmarks",
		},
	},
})

-- Every directory yazi enters counts toward zoxide's ranking, same as `cd` in the shell.
require("zoxide"):setup({ update_db = true })

-- `z` picker drawn inside yazi. See plugins/zoxide-popup.yazi/main.lua.
require("zoxide-popup"):setup()
