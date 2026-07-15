return {
    "ofcRS/nvim-acai",
    enabled = false,
    event = "InsertEnter",
    opts = {
        provider = "openai",
        providers = {
            openai = {
                api_key_env = "sk-adfa", -- or set to any non-empty value
                api_base = "http://localhost:1234/v1",

                model = "qwen2.5-coder-1.5b-instruct",
            },
        },
    },
}
