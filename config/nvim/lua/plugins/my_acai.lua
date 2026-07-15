return {
    -- 'name' acts as the ID for this entry
    name = "my-acai",
    enabled = false,

    -- 'dir' points to your local plugin directory
    -- Use os.getenv to ensure path works across setups
    dir = os.getenv("HOME") .. "/.config/nvim/lua/nvim-acai",

    -- lazy.nvim expects a module to export a 'setup' function
    -- to handle configuration (opts)
    event = "InsertEnter",
    opts = {
        provider = "openai",
        providers = {
            openai = {
                api_key = "sk-adfa", -- or set to any non-empty value
                api_base = "http://localhost:1234/v1",
                max_tokens = 4096,
                model = "qwen2.5-coder-1.5b-instruct",
            },
            --add a new provider
        },
    },

}
