-- Fallback markdownlint config (silences MD013/MD060 & friends), used only when
-- the file being linted has no project-local markdownlint config of its own.
local md_fallback_config = vim.fn.stdpath("config") .. "/.markdownlint.yaml"

local md_config_names = {
    ".markdownlint.jsonc",
    ".markdownlint.json",
    ".markdownlint.yaml",
    ".markdownlint.yml",
    ".markdownlint.cjs",
    ".markdownlint.mjs",
    ".markdownlint-cli2.jsonc",
    ".markdownlint-cli2.yaml",
    ".markdownlint-cli2.cjs",
    ".markdownlint-cli2.mjs",
}

-- Nearest project config walking up from `path`, else our fallback. Passing the
-- config explicitly is needed because markdownlint-cli2 reads the buffer from
-- stdin and would otherwise resolve config against the cwd, not the file.
local function md_config_for(path)
    if path == nil or path == "" then
        path = vim.uv.cwd()
    end
    return vim.fs.find(md_config_names, { path = path, upward = true })[1] or md_fallback_config
end

return {
    {
        "mfussenegger/nvim-lint",
        opts = {
            -- Event to trigger linters
            events = { "BufWritePost", "BufReadPost", "InsertLeave" },
            -- linters_by_ft = {
            --     fish = { "fish" },
            --     lua = { "stylua" },
            --     sh = { "shfmt" },
            --     c = { "clang_format" },
            --     cpp = { "clang_format" },
            --     sql = { "sqlfluff" },
            --     py = { "black" },
            -- },
            -- LazyVim extension to easily override linter options
            -- or add custom linters.
            ---@type table<string,table>
            linters = {
                -- Mason ships golangci-lint v2, but several of our Go repos
                -- still pin the v1 binary and a v1-format .golangci.yml, which
                -- v2 refuses to load (exit code 3). The shim picks the binary
                -- that matches whichever config the buffer sits under.
                golangcilint = {
                    cmd = vim.fn.stdpath("config") .. "/bin/golangci-lint-shim.sh",
                },
                ["markdownlint-cli2"] = {
                    args = {
                        "--config",
                        function()
                            return md_config_for(vim.api.nvim_buf_get_name(0))
                        end,
                        "-",
                    },
                },
                -- -- Example of using selene only when a selene.toml file is present
                -- selene = {
                --   -- `condition` is another LazyVim extension that allows you to
                --   -- dynamically enable/disable linters based on the context.
                --   condition = function(ctx)
                --     return vim.fs.find({ "selene.toml" }, { path = ctx.filename, upward = true })[1]
                --   end,
                -- },
            },
        },
    },

    -- The markdown extra also runs markdownlint-cli2 as a formatter (--fix), so
    -- feed it the same config or it "fixes" the rules we just silenced.
    {
        "stevearc/conform.nvim",
        optional = true,
        opts = {
            formatters = {
                ["markdownlint-cli2"] = {
                    args = function(_, ctx)
                        return { "--config", md_config_for(ctx.filename), "--fix", "$FILENAME" }
                    end,
                },
            },
        },
    },
}
