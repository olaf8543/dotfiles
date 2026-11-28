--- The `dart` on PATH is a mise shim, and it refuses to run anywhere no Flutter
--- version is set, so the language server never started. Run the Dart that
--- ships inside the Flutter SDK instead: that is the SDK `flutter pub get`
--- resolved package:flutter against, so the server sees the same packages.
---
--- Lookup order: $FLUTTER_ROOT, mise's newest installed Flutter, then whatever
--- `dart` PATH finds.
---@return string
local function flutter_dart()
	-- Built up rather than written as a literal: a nil FLUTTER_ROOT in slot 1
	-- would end ipairs before it reached the mise path.
	local roots = { vim.fn.expand("~/.local/share/mise/installs/flutter/latest") }
	if vim.env.FLUTTER_ROOT and vim.env.FLUTTER_ROOT ~= "" then
		table.insert(roots, 1, vim.env.FLUTTER_ROOT)
	end
	for _, root in ipairs(roots) do
		if vim.fn.executable(root .. "/bin/dart") == 1 then
			return root .. "/bin/dart"
		end
	end
	return "dart"
end

---@type vim.lsp.Config
return {
	cmd = { flutter_dart(), "language-server", "--protocol=lsp" },
}
