-- Stow links this directory to ~/.config/rex; Rex loads init.lua on the server.
-- After editing: rex config check && rex config reload

-- Option + arrows navigate tabs.
rex.bind("alt+down", "client.tab.next")
rex.bind("alt+up", "client.tab.previous")

-- Rex labels every new terminal pane "shell", and a tab whose pane runs only
-- its shell shows that label. Command + T opens the tab with the pane labeled
-- after the server's login shell (fish) instead, in the current pane's folder.
local shell_name = (os.getenv("SHELL") or ""):match("([^/]+)$") or "shell"

rex.action {
  name = "new_shell_tab",
  title = "New Tab",
  run = function(ctx)
    local cwd
    if ctx.block_id then
      local p = rex.call("block.method", {
        session_id = ctx.session_id, block_id = ctx.block_id, method = "process",
      })
      if p and p.foreground then cwd = p.foreground.cwd end
    end
    local _, err = rex.call("session.new_window", {
      session_id = ctx.session_id,
      layout = { block = {
        flavor = "com.superlogical.terminal.shell",
        label = shell_name,
        options = { cwd = cwd },
      } },
    })
    if err then error("new_shell_tab: " .. tostring(err)) end
  end,
}
rex.bind("cmd+t", "new_shell_tab")

-- https://github.com/almonk/rex-projects (requires control API revision 17).
require("projects").setup {
  roots = { "~/Dev" },
  shell_label = shell_name,
}
rex.bind("ctrl+cmd+n", "new_project_session")

-- Dispatch as a block (dispatch/), which needs Rex Server 1.1. It does what
-- the dispatch command does, and shares its state and plugins. Settings, all
-- optional: repos, workspaces, worktrees, worktrees_dir, label, prompt,
-- issue_limit, agents, and plugins, as in ~/Dev/dispatch/config.example.toml
-- but with agents = { { name = …, command = { … } } } for [[agent]].
rex.plugin { name = "castro.dispatch", module = "dispatch.block" }

-- Opens it beside the current pane, on the project of the pane's folder.
rex.action {
  name = "open_dispatch",
  title = "Dispatch",
  run = function(ctx)
    local p = rex.call("block.method", {
      session_id = ctx.session_id, block_id = ctx.block_id, method = "process",
    })
    local _, err = rex.call("session.new_split", {
      session_id = ctx.session_id,
      anchor_id = ctx.block_id,
      direction = "horizontal",
      side = "after",
      layout = { block = {
        flavor = "castro.dispatch.issues",
        label = "dispatch",
        options = { dir = p and p.foreground and p.foreground.cwd },
      } },
    })
    if err then error("open_dispatch: " .. tostring(err)) end
  end,
}
