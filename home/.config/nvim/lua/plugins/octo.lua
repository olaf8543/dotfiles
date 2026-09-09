return {
  "pwntester/octo.nvim",
  opts = {
    -- LazyVim's octo extra turns this on, which makes every PR/issue query ask
    -- for ProjectsV2 fields. The gh token has no read:project scope, so GitHub
    -- rejects the whole query. Off means the fragment is never added.
    default_to_projects_v2 = false,
  },
}
