-- Multiple cursors driven by native Vim commands: once cursors exist, every
-- motion, operator, text object, `.`, macro and insert-mode edit is applied
-- at each cursor.
return {
  {
    "jake-stewart/multicursor.nvim",
    branch = "1.0",
    event = "VeryLazy",
    config = function()
      local mc = require("multicursor-nvim")
      mc.setup()

      local set = vim.keymap.set

      -- Visual-block `I` / `A` leave a real cursor on every selected line.
      set("x", "I", mc.insertVisual, { desc = "Multicursor insert" })
      set("x", "A", mc.appendVisual, { desc = "Multicursor append" })

      -- Add a cursor at the next / previous match of the word or selection.
      set({ "n", "x" }, "<C-n>", function() mc.matchAddCursor(1) end, { desc = "Add cursor at next match" })
      set({ "n", "x" }, "<C-p>", function() mc.matchAddCursor(-1) end, { desc = "Add cursor at prev match" })

      -- Add a cursor on the line above / below.
      set({ "n", "x" }, "<M-Up>", function() mc.lineAddCursor(-1) end, { desc = "Add cursor above" })
      set({ "n", "x" }, "<M-Down>", function() mc.lineAddCursor(1) end, { desc = "Add cursor below" })

      set({ "n", "x" }, "<leader>ms", function() mc.matchSkipCursor(1) end, { desc = "Skip next match" })
      set({ "n", "x" }, "<leader>mS", function() mc.matchSkipCursor(-1) end, { desc = "Skip prev match" })
      set({ "n", "x" }, "<leader>ma", mc.matchAllAddCursors, { desc = "Add cursors at all matches" })
      set({ "n", "x" }, "<leader>mj", function() mc.lineSkipCursor(1) end, { desc = "Skip line below" })
      set({ "n", "x" }, "<leader>mk", function() mc.lineSkipCursor(-1) end, { desc = "Skip line above" })
      set({ "n", "x" }, "<leader>mt", mc.toggleCursor, { desc = "Toggle cursor here" })
      set("x", "<leader>mm", mc.matchCursors, { desc = "Cursors at regex matches in selection" })
      set("x", "<leader>m/", mc.splitCursors, { desc = "Split selection by regex" })
      set("n", "<leader>m=", mc.alignCursors, { desc = "Align cursors" })
      set("n", "<leader>mr", mc.restoreCursors, { desc = "Restore cleared cursors" })

      -- Ctrl+click to add / remove cursors.
      set("n", "<C-LeftMouse>", mc.handleMouse)
      set("n", "<C-LeftDrag>", mc.handleMouseDrag)
      set("n", "<C-LeftRelease>", mc.handleMouseRelease)

      -- Only active while there are multiple cursors.
      mc.addKeymapLayer(function(layer)
        layer({ "n", "x" }, "<Left>", mc.prevCursor)
        layer({ "n", "x" }, "<Right>", mc.nextCursor)
        layer({ "n", "x" }, "<leader>mx", mc.deleteCursor)
        layer("n", "<Esc>", function()
          if not mc.cursorsEnabled() then
            mc.enableCursors()
          else
            mc.clearCursors()
          end
        end)
      end)

      local hl = vim.api.nvim_set_hl
      hl(0, "MultiCursorCursor", { reverse = true })
      hl(0, "MultiCursorVisual", { link = "Visual" })
      hl(0, "MultiCursorSign", { link = "SignColumn" })
      hl(0, "MultiCursorMatchPreview", { link = "Search" })
      hl(0, "MultiCursorDisabledCursor", { reverse = true })
      hl(0, "MultiCursorDisabledVisual", { link = "Visual" })
      hl(0, "MultiCursorDisabledSign", { link = "SignColumn" })
    end,
  },
  {
    "folke/which-key.nvim",
    opts = { spec = { { "<leader>m", group = "multicursor" } } },
  },
}
