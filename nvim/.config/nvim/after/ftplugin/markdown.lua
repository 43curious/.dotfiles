vim.opt_local.wrap = true
vim.opt_local.linebreak = true
vim.opt_local.breakindent = true
vim.opt_local.breakindentopt = "list:-1" -- Align wrapped text under the first word of a list item.
vim.opt_local.smoothscroll = true

-- Counted motions still follow the relative line numbers.
for _, key in ipairs({ "j", "k" }) do
  vim.keymap.set({ "n", "x" }, key, function()
    return vim.v.count == 0 and "g" .. key or key
  end, { buffer = true, expr = true })
end

vim.b.undo_ftplugin = vim.b.undo_ftplugin .. [[

setlocal wrap< linebreak< breakindent< breakindentopt< smoothscroll<
nunmap <buffer> j
nunmap <buffer> k
xunmap <buffer> j
xunmap <buffer> k
]]
