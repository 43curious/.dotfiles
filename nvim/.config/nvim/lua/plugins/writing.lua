-- Distraction-free writing: no completion menu in prose buffers.
-- LSP clients are detached for the same filetypes in config/autocmds.lua.
return {
  {
    "saghen/blink.cmp",
    opts = {
      enabled = function()
        return not vim.tbl_contains(vim.g.writing_filetypes or {}, vim.bo.filetype)
      end,
    },
  },
}
