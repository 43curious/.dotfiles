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
-- Each new project session also opens Dispatch on that project, in a tab
-- after the shell (~/Dev/dispatch).
require("projects").setup {
  roots = { "~/Dev" },
  tabs = { { label = "dispatch", command = { "dispatch" } } },
}
rex.bind("ctrl+cmd+n", "new_project_session")
