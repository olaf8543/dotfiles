local keymap = vim.keymap
local opts = { noremap = true, silent = true }

-- Insert mode
keymap.set("i", "jj", "<Esc>", { desc = "Exit insert mode" })
keymap.set("i", "<C-a>", "<Esc>A;<Esc>", { desc = "Append ; and exit insert mode" })
keymap.set("i", "<C-j>", "<Esc>A;<CR>", { desc = "Append ; and open a new line" })

-- Keep the cursor still while joining, centred while jumping
keymap.set("n", "J", "mzJ`z", { desc = "Join lines (keep cursor position)" })
keymap.set("n", "<C-d>", "<C-d>zz", { desc = "Scroll down (center cursor)" })
keymap.set("n", "<C-u>", "<C-u>zz", { desc = "Scroll up (center cursor)" })
keymap.set("n", "n", "nzzzv", { desc = "Next match (center cursor)" })
keymap.set("n", "N", "Nzzzv", { desc = "Previous match (center cursor)" })

keymap.set("n", "Q", "<nop>", { desc = "Disable Ex mode" })

-- Do things without updating the registers
keymap.set("n", "x", '"_x')
keymap.set("x", "<leader>v", [["_dP]], { desc = "Paste without yanking deleted text" })
keymap.set("n", "<Leader>p", '"0p')
keymap.set("n", "<Leader>P", '"0P')
keymap.set("v", "<Leader>p", '"0p')
keymap.set("n", "<Leader>c", '"_c')
keymap.set("n", "<Leader>C", '"_C')
keymap.set("v", "<Leader>c", '"_c')
keymap.set("v", "<Leader>C", '"_C')
keymap.set({ "n", "v" }, "<leader>d", [["_d]], { desc = "Delete without yanking" })
keymap.set("n", "<Leader>D", '"_D')
keymap.set("v", "<Leader>D", '"_D')

-- System clipboard
keymap.set({ "n", "v" }, "<leader>y", [["+y]], { desc = "Yank to system clipboard" })
keymap.set("n", "<leader>Y", [["+Y]], { desc = "Yank line to system clipboard" })

-- Increment/decrement
keymap.set("n", "+", "<C-a>")
keymap.set("n", "-", "<C-x>")

-- Delete a word backwards
keymap.set("n", "dw", 'vb"_d')

-- Select all
keymap.set("n", "<C-a>", "gg<S-v>G")

-- Jumplist (<Tab> is taken by :tabnext, and terminals send <C-i> as <Tab>)
keymap.set("n", "<C-m>", "<C-i>", opts)

-- New tab
keymap.set("n", "te", ":tabedit<CR>")
keymap.set("n", "<tab>", ":tabnext<CR>", opts)
keymap.set("n", "<s-tab>", ":tabprev<CR>", opts)
-- Split window
keymap.set("n", "ss", ":split<Return>", opts)
keymap.set("n", "sv", ":vsplit<Return>", opts)
-- Move window
keymap.set("n", "sh", "<C-w>h")
keymap.set("n", "sk", "<C-w>k")
keymap.set("n", "sj", "<C-w>j")
keymap.set("n", "sl", "<C-w>l")

keymap.set(
	"n",
	"<leader>.r",
	[[:%s/\<<C-r><C-w>\>/<C-r><C-w>/gI<Left><Left><Left>]],
	{ desc = "Replace current word in entire file" }
)

keymap.set("n", "gce", "o<esc>Vcx<esc><cmd>normal gcc<cr>fxa<bs><esc>kJA", { desc = "Add comment at end of line" })

keymap.set("n", "<leader>i", function()
	vim.lsp.inlay_hint.enable(not vim.lsp.inlay_hint.is_enabled({ bufnr = 0 }), { bufnr = 0 })
end, { desc = "Toggle inlay hints" })

-- Yank current file path
keymap.set("n", "<leader>yf", function()
	require("owen.utils.editor").yank_relative_path_with_line()
end, { desc = "Yank relative path with line number" })

keymap.set("n", "<leader>yp", function()
	require("owen.utils.editor").yank_absolute_path_with_line()
end, { desc = "Yank absolute path with line number" })

keymap.set("v", "<leader>cc", ":<C-u>lua require('owen.utils.editor').copy_as_codeblock()<CR>")
