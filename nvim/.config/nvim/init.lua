-- Use the terminal's live palette, including when Rex switches themes.
vim.opt.termguicolors = false
vim.opt.fillchars:append({ eob = " " })

-- Match Rex's text and background without reversing them on the status line.
vim.api.nvim_set_hl(0, "StatusLine", { link = "Normal" })
vim.api.nvim_set_hl(0, "StatusLineNC", { link = "Normal" })

vim.opt.number = true
vim.opt.relativenumber = true
vim.opt.cursorline = true
vim.opt.cursorlineopt = "number"
vim.api.nvim_set_hl(0, "LineNr", { ctermfg = 8 })
vim.api.nvim_set_hl(0, "CursorLineNr", { bold = true }) -- Inherit Rex's foreground.

vim.opt.ignorecase = true
vim.opt.smartcase = true
vim.g.mapleader = " "

vim.pack.add({
  "https://github.com/nvim-mini/mini.pick",
  "https://github.com/stevearc/oil.nvim",
}, { confirm = false })

require("oil").setup({
  columns = {},
  view_options = { show_hidden = true, sort = { { "name", "asc" } }, natural_order = false },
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

local function list_directory(dir)
  if vim.fn.isdirectory(dir) == 0 then return {} end
  local entries = { { text = "./", path = dir }, { text = "../", path = vim.fs.dirname(dir) } }
  for name, kind in vim.fs.dir(dir) do
    local path = vim.fs.joinpath(dir, name)
    local subdir = kind == "directory" or (kind == "link" and vim.fn.isdirectory(path) == 1)
    table.insert(entries, { text = name .. (subdir and "/" or ""), path = path })
  end
  return entries
end

-- Keep the whole path editable, but fuzzy-match only the last component.
map("n", "<leader>f", function()
  local start = require("oil").get_current_dir() or vim.fn.expand("%:p:h")
  local dir, entries, query

  local function set_path(path)
    pick.set_picker_query(vim.fn.split(vim.fn.fnamemodify(path, ":p:~"), [[\zs]]))
  end

  local function match()
    local path = table.concat(pick.get_picker_query())
    local prefix = path:match("^.*/") or "."
    local folder = vim.fs.normalize(vim.fs.abspath(prefix), { expand_env = false })
    if folder ~= dir then dir, entries = folder, list_directory(folder) end
    query = path:match("[^/]*$")
    local items = query == "" and entries or vim.fn.matchfuzzy(entries, query, { key = "text" })
    pick.set_picker_items(items, { do_match = false, querytick = pick.get_querytick() })
  end

  local function complete()
    local item = pick.get_picker_matches().current
    if item then set_path(item.path) end
  end

  local function backspace()
    local chars = pick.get_picker_query()
    local caret = pick.get_picker_state().caret
    local before = table.concat(chars, "", 1, caret - 1)
    if before == "~/" and caret > #chars then return set_path(vim.fs.dirname(dir)) end
    local prefix = before:gsub("[^/]+/*$", "")
    if prefix == before then return end

    -- Setting a query moves the caret to the end. Keep it before the untouched suffix.
    local suffix = table.concat(chars, "", caret)
    pick.set_picker_query(vim.fn.split(prefix .. suffix, [[\zs]]))
    if suffix ~= "" then
      vim.api.nvim_feedkeys(vim.keycode("<Left>"):rep(#chars - caret + 1), "in", false)
    end
  end

  pick.start({
    window = { config = { width = math.floor(vim.o.columns * 0.9) } },
    source = {
      name = "Find file",
      items = function()
        set_path(start)
        return {}
      end,
      match = match,
      show = function(buf, items)
        pick.default_show(buf, items, vim.fn.split(query or "", [[\zs]]))
      end,
    },
    mappings = {
      toggle_preview = "",
      delete_char = "",
      delete_word = "",
      backspace = { char = "<BS>", func = backspace },
      complete = { char = "<Tab>", func = complete },
      parent = { char = "<C-w>", func = function() set_path(vim.fs.dirname(dir)) end },
    },
  })
end, { desc = "Find file or directory" })
