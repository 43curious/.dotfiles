-- Use the terminal's live palette, including when Rex switches themes.
vim.opt.termguicolors = false
vim.opt.fillchars:append({ eob = " " })

-- Match Rex's text and background without reversing them on the status line.
vim.api.nvim_set_hl(0, "StatusLine", { link = "Normal" })
vim.api.nvim_set_hl(0, "StatusLineNC", { link = "Normal" })

vim.opt.number = true
vim.opt.ignorecase = true
vim.opt.smartcase = true
vim.g.mapleader = " "

vim.pack.add({
  "https://github.com/nvim-mini/mini.pick",
  "https://github.com/stevearc/oil.nvim",
}, { confirm = false })

require("oil").setup({
  columns = {},
  win_options = { number = false, relativenumber = false },
  view_options = { sort = { { "name", "asc" } }, natural_order = false },
  delete_to_trash = true,
  keymaps = { ["<C-l>"] = false }, -- Keep Neovim's clear-multicursors shortcut.
})
vim.api.nvim_set_hl(0, "OilDir", { ctermfg = 4 }) -- Match Fish's blue directories.

local pick = require("mini.pick")
pick.setup({ source = { show = pick.default_show } })
-- CursorLine has no terminal background in the default colorscheme.
vim.api.nvim_set_hl(0, "MiniPickMatchCurrent", { reverse = true })

local map = vim.keymap.set
map("n", "-", "<cmd>Oil<cr>", { desc = "Edit parent directory" })
map("n", "<leader>e", "<cmd>Oil<cr>", { desc = "Edit parent directory" })
map("n", "<leader>b", pick.builtin.buffers, { desc = "Find buffer" })
map("n", "<leader>f", function()
  -- Git includes tracked dotfiles and skips ignored build output.
  if vim.fs.root(vim.fn.getcwd(), ".git") then
    pick.builtin.files({ tool = "git" })
  elseif vim.fn.executable("rg") == 1 then
    pick.builtin.files({ tool = "rg" })
  else
    pick.builtin.cli({
      command = { "find", ".", "-path", "*/.*", "-prune", "-o", "-type", "f", "-print" },
    })
  end
end, { desc = "Find file" })
