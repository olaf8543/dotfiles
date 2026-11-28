vim.api.nvim_create_user_command("ToggleFormatter", function()
	require("owen.utils.editor").toggle_formatter()
end, { desc = "Toggle formatter for current buffer" })

vim.api.nvim_create_user_command("OmarchyTheme", function()
	require("owen.utils.omarchy").reload()
end, { desc = "Reapply the current Omarchy theme" })
