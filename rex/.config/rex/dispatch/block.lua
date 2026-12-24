-- Dispatch as a Rex block: pick a GitHub issue and hand it to a coding agent.
-- A port of the dispatch command (~/Dev/dispatch), which it shares its state
-- and plugins with. init.lua declares it and lists its settings.
local data = require("dispatch.data")
local jobs = require("dispatch.jobs")
local model = require("dispatch.model")
local state = require("dispatch.state")
local text = require("dispatch.text")
local view = require("dispatch.view")

local spawn = jobs.spawn

local function say(m, message, is_err)
  m.status, m.is_err = message, is_err or false
end

-- Starts a task. If the code in it fails, the footer says so.
local function task(self, fn)
  spawn(self, fn, function(message) say(self.cache, message, true) end)
end

-- Changes the state on disk, and shows what other copies saved too.
local function save(m, change)
  local st, err = state.update(change)
  if st then
    m.st = st
  else
    change(m.st)
    say(m, err, true)
  end
  model.changed(m)
end

-- ---- Loading

local function load_issues(self, repo)
  local m = self.cache
  if m.loading[repo] then return end
  m.loading[repo] = true
  task(self, function()
    local list, err = data.issues(repo)
    m.loading[repo] = nil
    m.issues_err[repo] = err
    m.issues[repo] = list or m.issues[repo]
    model.changed(m)
  end)
end

-- Loads what the current source shows, if it isn't loaded yet.
local function load_source(self)
  local m = self.cache
  local repo = model.source(m).repo
  if repo and not m.issues[repo.name] then load_issues(self, repo.name) end
end

local function load_repos(self)
  local m = self.cache
  m.repos_loading = true
  task(self, function()
    local repos, err = data.repos()
    m.repos_loading = false
    m.repos_err = err
    if repos then
      local found = false
      for _, r in ipairs(m.here and repos or {}) do
        if r.name:lower() == m.here.name:lower() then
          r.dir, found = m.here.dir, true -- the checkout Dispatch was opened in
        end
      end
      if m.here and not found then table.insert(repos, 1, m.here) end
      m.repos = repos
    end
    model.changed(m)
    load_source(self)
  end)
end

local function run_plugin(self, p)
  local m = self.cache
  if p.running then return end
  p.running = true
  task(self, function()
    m.outputs[p.name] = data.run_plugin(p)
    p.running = false
    model.changed(m)
  end)
end

local function poll_agents(self)
  local m = self.cache
  if m.polling then return end
  m.polling = true
  spawn(self, function()
    local states = data.agent_states(m.st.assignments)
    m.agents_now, m.polling = states, false
    model.changed(m)
  end, function() m.polling = false end)
end

-- ---- Moving around

local function top_of_list(m)
  m.sel, m.top, m.scroll = nil, 0, 0
end

local function set_source(self, key)
  local m = self.cache
  m.search.text = ""
  if key ~= m.src then
    m.src = key
    top_of_list(m)
    if not m.here then
      -- Only a Dispatch for every project remembers where it was.
      save(m, function(s) s.source = key end)
    end
  end
  model.changed(m)
  load_source(self)
end

local function move(m, d)
  local rows = model.rows(m)
  if #rows == 0 then return end
  local i = math.max(1, math.min(#rows, model.cursor(m, rows) + d))
  if rows[i].key ~= m.sel then m.scroll = 0 end
  m.sel = rows[i].key
end

-- ---- Pickers. options are { label, hint, value, style }.

local function open_picker(m, title, options, pick)
  m.modal = { title = title, options = options, pick = pick, cur = 1, field = rex.tui.field{ text = "" } }
end

-- Asks for a project, offering first at the top if it is set.
local function pick_repo(m, title, first, pick)
  local options = {}
  for _, r in ipairs(m.repos) do
    local o = { label = r.name, hint = text.tilde(r.dir), value = r }
    table.insert(options, first and r.name == first.name and 1 or #options + 1, o)
  end
  open_picker(m, title, options, pick)
end

local function launch(self, row, agent, session, label)
  local m = self.cache
  say(m, "starting " .. agent.name .. "…")
  task(self, function()
    local a, problem = data.launch(row, agent, session, label)
    if not a then return say(m, "launch failed: " .. problem, true) end
    m.agents_now[row.key] = { block = a.block_id, now = "running" }
    say(m, ("%s is on it in %s · ^o to jump there"):format(a.agent, a.label))
    if problem then say(m, m.status .. " · " .. problem, true) end
    jobs.host(function()
      save(m, function(s)
        s.assignments[row.key] = a
        s.status[row.key] = nil
      end)
    end)
  end)
end

local function pick_target(self, row, agent, sessions)
  local m = self.cache
  local name = data.short(row.repo.name) .. "-" .. (row.issue and row.issue.number or "task")
  local taken = {}
  for _, s in ipairs(sessions) do taken[s.label or ""] = true end
  local label, n = name, 2
  while taken[label] do label, n = name .. "-" .. n, n + 1 end

  local self_id = rex.block(self.id).session_id
  local before = m.st.assignments[row.key]
  local options, rest = { { label = "new session", hint = label } }, {}
  for _, s in ipairs(sessions) do
    local o = { label = s.label or s.session_id, value = s }
    if s.session_id == self_id and m.here then
      o.hint = "new tab here"
      table.insert(options, 1, o)
    elseif before and s.session_id == before.session_id then
      o.hint = "where " .. before.agent .. " worked on it"
      options[#options + 1] = o
    else
      o.hint = s.session_id == self_id and "this session" or ""
      rest[#rest + 1] = o
    end
  end
  for _, o in ipairs(rest) do options[#options + 1] = o end
  open_picker(m, "Open " .. agent.name .. " in", options, function(o)
    launch(self, row, agent, o.value, label)
  end)
end

local function pick_agent(self, row)
  local m = self.cache
  local options = {}
  for _, a in ipairs(m.agents) do
    options[#options + 1] = { label = a.name, hint = text.clip((table.concat(a.command, " "):gsub("%s+", " ")), 32), value = a }
  end
  if #options == 0 then return say(m, "no agent is installed: claude, codex, or agy", true) end
  open_picker(m, "Hand " .. row.id .. " to", options, function(o)
    task(self, function()
      local sessions, err = data.sessions()
      if not sessions then return say(m, err, true) end
      jobs.host(function() pick_target(self, row, o.value, sessions) end)
    end)
  end)
end

-- Runs a change on GitHub, then loads the repository's issues again.
local function edit(self, repo, done, ...)
  local m, args = self.cache, { ... }
  task(self, function()
    local ok, err = data.edit(args[1], repo, unpack(args, 2))
    if not ok then return say(m, err, true) end
    say(m, done)
    load_issues(self, repo)
  end)
end

local function pick_status(self, row)
  local m = self.cache
  local options = { { label = "Automatic", hint = "from agents, PRs and assignees" } }
  local names = row.issue and { "Backlog", "Todo", "In Progress", "In Review", "Done" }
    or { "New", "In Progress", "In Review", "Done" }
  for _, s in ipairs(names) do
    local hint = s == row.status and "now" or s == "Done" and row.issue and "closes the issue on GitHub" or ""
    options[#options + 1] = { label = s, hint = hint, value = s, style = model.STATUS[s].style }
  end
  open_picker(m, "Status of " .. row.id, options, function(o)
    save(m, function(s) s.status[row.key] = o.value end)
    if o.value == "Done" and row.issue then
      local n = row.issue.number
      edit(self, row.repo.name, "closed #" .. n, "close", n)
    end
  end)
end

local function file_item(self, row, repo)
  local m = self.cache
  local when = row.time and os.date(" on %Y-%m-%d", row.time) or ""
  local body = ("From %s, posted by %s%s.\n\n---\n\n%s"):format(row.feed, row.id, when, row.body)
  if row.url ~= "" then body = body .. "\n\n" .. row.url end
  task(self, function()
    local url, err = data.file(repo.name, text.clip(row.title, 120), body)
    if not url then return say(m, "could not file it: " .. err, true) end
    say(m, "filed " .. url)
    jobs.host(function() save(m, function(s) s.filed[row.key] = url end) end)
    load_issues(self, repo.name)
  end)
end

-- ---- Keys

local function refresh(self)
  local m = self.cache
  m.issues = {}
  say(m, "refreshing…")
  load_repos(self)
  for _, p in ipairs(m.plugins) do run_plugin(self, p) end
end

-- What keys do, whatever is selected.
local global = {
  up = function(self) move(self.cache, -1) end,
  down = function(self) move(self.cache, 1) end,
  pagedown = function(self) self.cache.scroll = self.cache.scroll + math.floor(self.cache.desc_h / 2) end,
  pageup = function(self) self.cache.scroll = math.max(0, self.cache.scroll - math.floor(self.cache.desc_h / 2)) end,
  esc = function(self)
    local m = self.cache
    if m.search.text == "" then return self:close() end
    m.search.text = ""
  end,
  ["ctrl+c"] = function(self) self:close() end,
  ["ctrl+g"] = function(self)
    local options = {}
    for _, s in ipairs(model.sources(self.cache)) do
      options[#options + 1] = { label = s.label, hint = s.feed and "feed" or text.tilde(s.repo.dir), value = s.key }
    end
    open_picker(self.cache, "Go to", options, function(o) set_source(self, o.value) end)
  end,
  ["ctrl+r"] = refresh,
  ["ctrl+l"] = function(self)
    local m = self.cache
    m.show_usage = true
    for _, p in ipairs(m.plugins) do
      if (m.outputs[p.name] or {}).kind == "usage" then run_plugin(self, p) end
    end
  end,
}
global["ctrl+p"], global["ctrl+k"] = global.up, global.up
global["ctrl+n"], global["ctrl+j"] = global.down, global.down
global["ctrl+d"], global["ctrl+u"] = global.pagedown, global.pageup
global["ctrl+q"] = global["ctrl+c"]
for key, d in pairs({ tab = 1, ["shift+tab"] = -1 }) do
  global[key] = function(self)
    local all, i = model.sources(self.cache)
    if #all > 0 then set_source(self, all[(i - 1 + d) % #all + 1].key) end
  end
end

-- What keys do with the selected issue or message.
local on_row = {
  enter = function(self, row)
    if row.repo then return pick_agent(self, row) end
    pick_repo(self.cache, "Which project is it about?", nil, function(o)
      row.repo = o.value
      pick_agent(self, row)
    end)
  end,
  ["ctrl+s"] = pick_status,
  ["ctrl+t"] = function(self, row)
    local m = self.cache
    if not row.issue then return end
    if (m.me or "") == "" then return say(m, "gh has not said who you are yet", true) end
    local n, mine = row.issue.number, false
    for _, a in ipairs(row.issue.assignees) do mine = mine or a.login == m.me end
    edit(self, row.repo.name, mine and "unassigned you from #" .. n or "assigned #" .. n .. " to you",
      "edit", n, mine and "--remove-assignee" or "--add-assignee", "@me")
  end,
  ["ctrl+f"] = function(self, row)
    if not row.item then return end
    pick_repo(self.cache, "File as an issue in", row.repo, function(o) file_item(self, row, o.value) end)
  end,
  ["ctrl+o"] = function(self, row)
    local m = self.cache
    local a = m.st.assignments[row.key]
    if not a then return say(m, "no agent on this yet · enter to pick one") end
    task(self, function()
      local ok, err = data.jump(a)
      say(m, ok and "switched to " .. a.label or "could not switch Rex: " .. err, not ok)
    end)
  end,
  ["ctrl+b"] = function(self, row)
    local m = self.cache
    local url = row.url ~= "" and row.url or row.repo and "https://github.com/" .. row.repo.name
    if not url then return say(m, "it has no link") end
    task(self, function()
      local ok, err = data.open(url)
      say(m, ok and "opened " .. url or err, not ok)
    end)
  end,
}

local PICKER_MOVES = {
  down = 1, ["ctrl+n"] = 1, ["ctrl+j"] = 1, tab = 1,
  up = -1, ["ctrl+p"] = -1, ["ctrl+k"] = -1, ["shift+tab"] = -1,
}

local function picker_key(m, ev)
  local p = m.modal
  local shown = model.picker_options(p)
  if ev.key == "esc" or ev.key == "ctrl+c" then
    m.modal = nil
  elseif PICKER_MOVES[ev.key] then
    if #shown > 0 then p.cur = (p.cur - 1 + PICKER_MOVES[ev.key]) % #shown + 1 end
  elseif ev.key == "enter" then
    if #shown > 0 then
      m.modal = nil
      p.pick(shown[math.min(p.cur, #shown)])
    end
  else
    p.field:key(ev)
    p.cur = 1
  end
end

local function press(self, ev)
  local m = self.cache
  if m.show_usage then
    m.show_usage = false
    return
  end
  if m.modal then return picker_key(m, ev) end
  if global[ev.key] then return global[ev.key](self) end
  if on_row[ev.key] then
    local row = model.selected(m)
    if not row then return end
    if row.proj then
      if ev.key == "enter" then set_source(self, row.key) end
      return
    end
    return on_row[ev.key](self, row)
  end
  -- Anything else edits the search.
  local before = m.search.text
  m.search:key(ev)
  if m.search.text ~= before then top_of_list(m) end
end

-- ---- The block

rex.block_type{
  name = "castro.dispatch.issues",
  title = "Dispatch",
  description = "Lists the issues of your GitHub projects and hands them to coding agents.",
  options = { dir = "string?" }, -- opens on the project this folder is in

  -- Also runs when Rex restores the block, with self.state as it was.
  create = function(self)
    local m = model.new(self.cache)
    local st, err = state.read()
    m.st = st or { assignments = {}, status = {}, filed = {}, source = "" }
    if err then say(m, err, true) end
    m.search = rex.tui.field{ text = self.state.search or "" }
    m.sel = self.state.sel
    m.plugins = data.plugins()

    task(self, function()
      m.here = self.options.dir and data.repo_at(self.options.dir)
      m.src = self.state.src or m.here and "repo:" .. m.here.name or m.st.source
      load_repos(self)
    end)
    task(self, function()
      m.agents = data.agents()
      m.me = data.me()
    end)
    poll_agents(self)
    self:every(5, function()
      m.st = state.read() or m.st
      poll_agents(self)
    end)
    for _, p in ipairs(m.plugins) do
      run_plugin(self, p)
      self:every(p.interval, function() run_plugin(self, p) end)
    end
  end,

  key = function(self, ev)
    local m = self.cache
    press(self, ev)
    self.state.src, self.state.sel, self.state.search = m.src, m.sel, m.search.text
    self:redraw()
  end,

  on = {
    paste = function(self, ev)
      local m = self.cache
      local field = m.modal and m.modal.field or m.search
      field:insert(((ev.text or ""):gsub("%s+", " ")))
      if m.modal then m.modal.cur = 1 else top_of_list(m) end
      self:redraw()
    end,
  },

  close = function(self) jobs.clean(self) end,
  draw = function(self, frame) view.draw(self.cache, frame) end,
}
