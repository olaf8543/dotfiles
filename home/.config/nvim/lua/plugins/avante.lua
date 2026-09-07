-- Avante tuned for reading code, not writing it.
--
-- Workflow: select code in visual mode, press <leader>ai, ask a question about
-- it. <leader>as stops a running answer.
--
-- Two providers are configured:
--   codex  (default) -- the Codex CLI driven over the Agent Client Protocol,
--                       billed to a ChatGPT subscription. Needs `codex login`
--                       to have been run once.
--   openai           -- the plain HTTP API, billed per token. Needs
--                       $OPENAI_API_KEY. Switch with :AvanteSwitchProvider.

--- Used by both providers. `codex` accepts it through CODEX_CONFIG below; swap
--- models at runtime with <leader>am.
local MODEL = "gpt-5.6-terra"

--- Merged into the Codex session config, the same keys ~/.codex/config.toml
--- takes. Passed per-session, so the Codex CLI outside Neovim is unaffected.
local CODEX_SESSION_CONFIG = {
    model = MODEL,
    model_reasoning_effort = "medium",
    -- Belt to INITIAL_AGENT_MODE's braces: the sandbox is what actually
    -- refuses a write, the mode is what stops one being attempted.
    sandbox_mode = "read-only",
    -- Nothing inside a read-only sandbox is worth confirming, so Codex is told
    -- not to ask. A command that needs more than the sandbox allows fails and
    -- the model reads the error, rather than stopping for a decision.
    approval_policy = "never",
}

--- Working directory handed to the agent for a session.
---
--- avante derives it from Utils.root.get(), which asks the LSP first. In a Go
--- monorepo gopls answers with the module directory, so the agent lands in
--- terminal/services/<service> and every repo-relative path it reaches for --
--- CLAUDE.md, a sibling service -- misses. The git root is the answer it wants.
local function git_root()
    local start = vim.api.nvim_buf_get_name(0)
    if start == "" then start = assert(vim.uv.cwd()) end
    return vim.fs.root(start, ".git") or vim.uv.cwd()
end

--- Tools that write to disk or run commands. Removing them makes the `openai`
--- provider read-only. Does not apply to `codex`, which brings its own tools;
--- there the read-only sandbox in CODEX_SESSION_CONFIG is the equivalent.
local WRITE_TOOLS = {
    "bash",
    "create",
    "edit_file",
    "insert",
    "replace_in_file",
    "str_replace",
    "undo_edit",
    "write_to_file",
}

--- Appended to avante's built-in system prompt, not a replacement for it.
--- The response-style half is the "lite" level of ~/.agents/skills/caveman/SKILL.md.
--- Keep in sync with that file.
local SYSTEM_PROMPT = [[
## Response style: caveman lite

Compress the style, never the substance. Keep articles and full sentences --
lite is professional and tight, not broken grammar.

- Drop filler (just, really, basically, actually, simply), pleasantries (sure,
  certainly, of course, happy to), and hedging.
- Compression never grows output. If the terse phrasing is not shorter than the
  plain phrasing, use the plain phrasing.
- Never invent abbreviations (cfg, impl, req, res, fn). The tokenizer splits
  them the same as the full word: zero tokens saved, reader still decodes.
  Standard acronyms (DB, API, HTTP) are fine.
- Never drop not/never/no/only/except -- flipping the meaning costs more than
  any token saved. Numbers, units, technical terms, code blocks, and error
  strings stay exact.
- No decorative tables, no emoji, no narration of what you are about to do.
- Never say "You're right" or any variant. When challenged, push back if the
  evidence supports it.
- Drop to normal prose for security warnings and for multi-step sequences where
  terseness risks a misread. Resume after the clear part.

## Task: explain and review, do not edit

The user is reading code and asking about it. They are not asking you to change
it.

- Lead with the answer. The reasoning follows the answer, never precedes it.
- Quote the specific line or symbol under discussion, and cite it as
  `path/to/file.ext:line` relative to the project root.
- Explain what the code does, why it is shaped that way, and what breaks it.
  Name concrete failure cases: the input or state, and the wrong behaviour it
  produces. Skip generic advice like "consider adding tests".
- Read the surrounding code before answering. A selection is a fragment; the
  callers and the definitions it references usually decide the answer.
- Say plainly when you do not know, or when the code you would need is not in
  context. Ask for that file instead of guessing.
- Never edit a file, and never produce a diff or a rewritten block unless the
  user explicitly asks for one. A named function or a two-line sketch is the
  right size for a suggestion.

## Tool use: the minimum that answers the question

- Do not read repository convention files -- CLAUDE.md, AGENTS.md,
  CONTRIBUTING.md, README.md, linter and formatter configs. You are explaining
  code, not writing it, so house style does not change the answer.
- Read only what the answer depends on: the definitions and the callers of the
  symbols in the selection. When the selection already answers the question,
  answer it and run nothing.
- Prefer one grep, or one line-ranged read, over dumping a whole file.
- Use absolute paths. The working directory is not guaranteed to be the
  repository root.
]]

return {
    "yetone/avante.nvim",
    event = "VeryLazy",
    version = false, -- ⚠️ NEVER set this to "*"! It will break the plugin
    -- Build command: downloads prebuilt binary or compiles from source
    build = vim.fn.has("win32") ~= 0
        and "powershell -ExecutionPolicy Bypass -File Build.ps1 -BuildFromSource false"
        or "make",
    dependencies = {
        "nvim-lua/plenary.nvim",
        "MunifTanjim/nui.nvim",
        "folke/snacks.nvim",
        --- The below dependencies are optional
        "nvim-tree/nvim-web-devicons", -- or echasnovski/mini.icons
        {
            -- Support for image pasting
            "HakonHarnes/img-clip.nvim",
            event = "VeryLazy",
            opts = {
                default = {
                    embed_image_as_base64 = false,
                    prompt_for_file_name = false,
                    drag_and_drop = {
                        insert_mode = true,
                    },
                    use_absolute_path = true, -- Required for Windows
                },
            },
        },
        {
            -- Markdown rendering
            "MeanderingProgrammer/render-markdown.nvim",
            opts = {
                file_types = { "markdown", "Avante" },
            },
            ft = { "markdown", "Avante" },
        },
    },
    -- These two claim their lhs before avante's own mappings table does, which
    -- is the only place project_root can be injected: avante.api.ask overwrites
    -- Config.ask_opts wholesale on every call, so a setup-time value is gone
    -- after the first ask.
    keys = {
        {
            "<leader>ai",
            function() require("avante.api").ask({ project_root = git_root() }) end,
            mode = { "n", "v" },
            desc = "avante: ask about selection",
        },
        {
            "<leader>an",
            function() require("avante.api").ask({ new_chat = true, project_root = git_root() }) end,
            mode = { "n", "v" },
            desc = "avante: new conversation",
        },
    },
    ---@module 'avante'
    ---@type avante.Config
    opts = {
        provider = "codex",
        -- Agentic so the model can grep and read files around the selection.
        mode = "agentic",
        system_prompt = SYSTEM_PROMPT,
        disabled_tools = WRITE_TOOLS,
        acp_providers = {
            codex = {
                -- The Codex CLI speaks ACP only through this adapter. npx keeps
                -- it out of the global npm prefix; the first run downloads it.
                command = "npx",
                args = { "-y", "@agentclientprotocol/codex-acp" },
                -- env replaces the child environment wholesale, so HOME and
                -- PATH have to be repeated. Deliberately no OPENAI_API_KEY or
                -- CODEX_API_KEY: with neither set the adapter authenticates as
                -- the ChatGPT subscription `codex login` stored in ~/.codex.
                env = {
                    HOME = os.getenv("HOME"),
                    PATH = os.getenv("PATH"),
                    NODE_NO_WARNINGS = "1",
                    -- Run the codex on $PATH rather than the older copy the
                    -- adapter bundles as a dependency.
                    CODEX_PATH = vim.fn.exepath("codex"),
                    -- "read-only" | "agent" | "agent-full-access". Cycle it
                    -- from the sidebar with <leader>aM.
                    INITIAL_AGENT_MODE = "read-only",
                    CODEX_CONFIG = vim.json.encode(CODEX_SESSION_CONFIG),
                },
            },
        },
        providers = {
            openai = {
                endpoint = "https://api.openai.com/v1",
                -- Reads $OPENAI_API_KEY, or $AVANTE_OPENAI_API_KEY, or the
                -- stdout of a command if set to "cmd:<command>".
                api_key_name = "OPENAI_API_KEY",
                model = MODEL,
                -- Reasoning models are slow to the first token.
                timeout = 300000,
                extra_request_body = {
                    reasoning_effort = "medium",
                    max_completion_tokens = 32768,
                },
            },
        },
        behaviour = {
            auto_suggestions = false,
            -- Explanations should never touch the buffer.
            auto_apply_diff_after_generation = false,
            jump_result_buffer_on_finish = false,
            -- The current buffer is the thing being asked about.
            auto_add_current_file = true,
            auto_focus_sidebar = true,
            enable_token_counting = true,
            -- ACP tool kinds, not tool names. Everything here is a lookup,
            -- and the sandbox already refuses a write, so a prompt buys
            -- nothing. "edit", "delete" and "move" are deliberately absent:
            -- they still stop for a yes, which matters if <leader>aM ever
            -- takes the agent out of read-only.
            auto_approve_tool_permissions = { "read", "search", "fetch", "think", "execute", "other" },
            confirmation_ui_style = "inline_buttons",
            support_paste_from_clipboard = true,
        },
        windows = {
            position = "right",
            width = 45,
            wrap = true,
            sidebar_header = { include_model = true },
            ask = { start_insert = true },
        },
        selector = { provider = "snacks" },
        input = { provider = "snacks" },
        -- Typed into the sidebar input as "/name".
        shortcuts = {
            {
                name = "explain",
                description = "Explain the selection",
                details = "Walk through what the selected code does and why",
                prompt = "Explain the selected code. Cover what it does, why it "
                    .. "is written this way, and any behaviour a reader would "
                    .. "not predict from the names alone.",
            },
            {
                name = "review",
                description = "Review the selection for defects",
                details = "Find bugs and edge cases in the selected code",
                prompt = "Review the selected code. List every defect and edge "
                    .. "case you can justify, each with the input or state that "
                    .. "triggers it and the wrong behaviour that results. Say so "
                    .. "explicitly if you find nothing.",
            },
            {
                name = "trace",
                description = "Trace the selection through the codebase",
                details = "Find callers and callees of the selected code",
                prompt = "Trace the selected code through the repository. Who "
                    .. "calls it, what does it call, and what invariants do those "
                    .. "callers assume? Cite each as path:line.",
            },
        },
        mappings = {
            ask = "<leader>ai", -- also works on a visual selection
            new_ask = "<leader>an",
            stop = "<leader>as",
            focus = "<leader>af",
            refresh = "<leader>ar",
            edit = "<leader>ae",
            zen_mode = "<leader>az",
            select_history = "<leader>ah",
            select_acp_model = "<leader>am", -- the Codex model
            select_acp_mode = "<leader>aM", -- read-only / agent / full access
            select_model = "<leader>a?", -- only meaningful for `openai`
            toggle = {
                default = "<leader>at",
                debug = "<leader>aD",
                selection = "<leader>av",
                -- Unused: auto_suggestions is off. Parked off <leader>as.
                suggestion = "<leader>aU",
                repomap = "<leader>aR",
            },
            files = {
                -- No add_current here: this avante no longer binds it, and
                -- behaviour.auto_add_current_file already pulls the buffer in.
                add_all_buffers = "<leader>aB",
            },
            -- <Esc> and q close the sidebar; <C-c> aborts a running request.
            cancel = {
                normal = { "<C-c>", "<Esc>", "q" },
                insert = { "<C-c>" },
            },
        },
    },
}
