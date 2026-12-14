-- Autocmds are automatically loaded on the VeryLazy event
-- LazyVim defaults: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/autocmds.lua

vim.api.nvim_create_autocmd({ "BufEnter", "FileType" }, {
  group = vim.api.nvim_create_augroup("disable_spellcheck", { clear = true }),
  callback = function()
    vim.opt_local.spell = false
  end,
})

-- Writing mode: keep LSP (diagnostics, hover, completion sources) out of prose buffers.
-- Filetypes are listed in vim.g.writing_filetypes (config/options.lua).
vim.api.nvim_create_autocmd("LspAttach", {
  group = vim.api.nvim_create_augroup("writing_no_lsp", { clear = true }),
  callback = function(args)
    if vim.tbl_contains(vim.g.writing_filetypes or {}, vim.bo[args.buf].filetype) then
      vim.schedule(function()
        if vim.api.nvim_buf_is_valid(args.buf) then
          vim.lsp.buf_detach_client(args.buf, args.data.client_id)
        end
      end)
    end
  end,
})
