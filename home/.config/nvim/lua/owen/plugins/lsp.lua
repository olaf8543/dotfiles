require("mason").setup()
require("mason-tool-installer").setup({
	ensure_installed = {
		"tree-sitter-cli",
		"lua-language-server",
		"prettier",
		"prettierd",
		"selene",
		"shellcheck",
		"shfmt",
		"stylua",
		"eslint-lsp",
		"oxlint",
		"oxfmt",
		"tailwindcss-language-server",
		"vtsls",
		"rust-analyzer",
		-- Go
		"gopls",
		"golangci-lint",
		"goimports",
		"gofumpt",
		-- Python
		"pyright",
		"black",
		-- C / C++ / CMake
		"clangd",
		"neocmakelsp",
		-- Data, shell, docker, markdown, sql
		"json-lsp",
		"yaml-language-server",
		"taplo",
		"bash-language-server",
		"dockerfile-language-server",
		"docker-compose-language-service",
		"hadolint",
		"markdownlint-cli2",
		"sqlfluff",
		-- Svelte, Java
		"svelte-language-server",
		"jdtls",
	},
	auto_update = false,
	run_on_start = true,
})

local capabilities = {
	workspace = {
		fileOperations = {
			didRename = true,
			willRename = true,
		},
	},
}
vim.lsp.config("*", {
	capabilities = require("blink.cmp").get_lsp_capabilities(capabilities),
})

vim.lsp.enable({
	"eslint",
	"oxlint",
	"lua_ls",
	"cssls",
	"vtsls",
	"tailwindcss",
	"glsl_analyzer",
	"rust_analyzer",
	"gopls",
	"pyright",
	"clangd",
	"neocmake",
	"jsonls",
	"yamlls",
	"taplo",
	"bashls",
	"dockerls",
	"docker_compose_language_service",
	"svelte",
	"jdtls",
	"dartls",
})
