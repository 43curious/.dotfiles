-- What a Dispatch block shows, worked out from what it has loaded.
local data = require("dispatch.data")
local text = require("dispatch.text")

local M = {}

M.STATUS = {
  ["In Progress"] = { rank = 0, style = text.here },
  ["In Review"] = { rank = 1, style = text.review },
  Todo = { rank = 2, style = text.bold },
  New = { rank = 3, style = text.accent }, -- a feed item nobody has acted on
  Backlog = { rank = 4, style = text.dim },
  Filed = { rank = 5, style = text.dim }, -- a feed item filed as an issue
  Done = { rank = 6, style = text.magenta },
}

function M.new(m)
  m.repos, m.repos_loading = {}, true
  m.issues, m.issues_err, m.loading = {}, {}, {} -- by repository
  m.plugins, m.outputs = {}, {}
  m.agents, m.agents_now = {}, {}
  m.top, m.scroll, m.desc_h = 0, 0, 0
  m.version = 0
  return m
end

-- Call after changing what is loaded, so the rows are worked out again.
function M.changed(m) m.version = m.version + 1 end

-- The projects, then the feeds, and the index of the one shown.
function M.sources(m)
  local out, at = {}, 1
  for _, r in ipairs(m.repos) do
    out[#out + 1] = { key = "repo:" .. r.name, label = data.short(r.name), repo = r }
  end
  for _, p in ipairs(m.plugins) do
    local o = m.outputs[p.name]
    if o and o.kind == "feed" then out[#out + 1] = { key = "feed:" .. p.name, label = o.title, feed = o } end
  end
  for i, s in ipairs(out) do
    if s.key == m.src then at = i end
  end
  return out, at
end

-- The project or feed shown, or an empty one before the repositories load.
function M.source(m)
  local all, i = M.sources(m)
  return all[i] or { label = "…" }
end

-- What the agent on a row is doing: "running", "exited", "gone", or nil if
-- that isn't known yet.
function M.agent_now(m, key)
  local a, now = m.st.assignments[key], m.agents_now[key]
  return a and now and now.block == a.block_id and now.now or nil
end

local function status_of(m, key, is)
  if m.st.status[key] then return m.st.status[key] end
  local a = m.st.assignments[key]
  if a then
    local now = M.agent_now(m, key)
    if not now or now == "running" then return "In Progress" end
  end
  if not is then return m.st.filed[key] and "Filed" or a and "In Review" or "New" end
  if #is.prs > 0 or a then return "In Review" end
  return #is.assignees > 0 and "Todo" or "Backlog"
end

local function all_rows(m)
  local src, rows = M.source(m), {}
  if src.feed then
    for _, it in ipairs(src.feed.items) do
      local key = "item:" .. src.key:sub(6) .. ":" .. it.url .. it.title
      local row = { key = key, id = it.subtitle, title = it.title, body = it.body, url = it.url,
        item = it, feed = src.feed.title, time = it.at, status = status_of(m, key) }
      for _, r in ipairs(m.repos) do
        if it.repo and r.name:lower() == it.repo:lower() then row.repo = r end
      end
      rows[#rows + 1] = row
    end
  elseif src.repo then
    for _, is in ipairs(m.issues[src.repo.name] or {}) do
      local key = src.repo.name .. "#" .. is.number
      rows[#rows + 1] = { key = key, id = "#" .. is.number, title = is.title, body = is.body, url = is.url,
        repo = src.repo, issue = is, time = is.updated, status = status_of(m, key, is) }
    end
  end
  return rows
end

-- The projects and feeds, for an @ search.
local function project_rows(m)
  local rows = {}
  for _, s in ipairs(M.sources(m)) do
    local r = s.repo or {}
    rows[#rows + 1] = {
      key = s.key, id = s.label, proj = true, repo = s.repo, feed = s.feed, body = r.description or "",
      time = r.pushed,
      title = s.feed and ("feed · %d messages"):format(#s.feed.items) or r.dir and text.tilde(r.dir) or "not cloned",
    }
  end
  return rows
end

-- What an issue says besides its title and description, for the search.
local function details(row)
  local words = { row.status, row.repo and row.repo.name or "", row.id }
  if row.issue then
    words[#words + 1] = row.issue.author
    for _, l in ipairs(row.issue.labels) do words[#words + 1] = l.name end
    for _, a in ipairs(row.issue.assignees) do words[#words + 1] = a.login end
  end
  return text.lower(table.concat(words, " "))
end

local function search(rows, q)
  local hay, found, seen = {}, {}, {}
  -- The title comes first, so its matched letters can be highlighted.
  for i, r in ipairs(rows) do hay[i] = r.title .. "\1" .. r.id end
  local letters = utf8.len((q:gsub("%s", "")))
  for _, mt in ipairs(text.find(q, hay)) do
    if mt.score >= 3 * letters then -- scattered matches don't count
      local r = rows[mt.index]
      r.hits, r.score, seen[mt.index] = mt.hits, mt.score, true
      found[#found + 1] = r
    end
  end
  -- Then rows that hold every word somewhere else. They rank like a title
  -- match that is in one piece but not at a word start.
  for i, r in ipairs(rows) do
    if not seen[i] then
      local meta, body = details(r), text.lower(r.body)
      local in_meta, in_all = true, true
      for w in text.lower(q):gmatch("%S+") do
        local here = meta:find(w, 1, true)
        in_meta = in_meta and here
        in_all = in_all and (here or body:find(w, 1, true))
      end
      if in_all then
        r.in_body, r.score = not in_meta, 6 * letters
        found[#found + 1] = r
      end
    end
  end
  return text.sort(found, function(a, b) return a.score > b.score end)
end

local function work_out_rows(m)
  local q = m.search.text:gsub("^%s+", ""):gsub("%s+$", "")
  if q:sub(1, 1) == "@" then
    local rows, names, out = project_rows(m), {}, {}
    q = q:sub(2):gsub("^%s+", "")
    if q == "" then return rows end
    for i, r in ipairs(rows) do names[i] = r.id end
    for i, mt in ipairs(text.find(q, names)) do
      out[i] = rows[mt.index]
      out[i].hits = mt.hits
    end
    return out
  end
  local rows = all_rows(m)
  if q ~= "" then return search(rows, q) end
  return text.sort(rows, function(a, b)
    local x, y = M.STATUS[a.status].rank, M.STATUS[b.status].rank
    if x ~= y then return x < y end
    return (a.time or 0) > (b.time or 0)
  end)
end

-- The list as shown: by status, or by match when searching.
function M.rows(m)
  local key = m.version .. "\0" .. tostring(m.src) .. "\0" .. m.search.text
  if m.rows_key ~= key then m.rows_key, m.rows = key, work_out_rows(m) end
  return m.rows
end

function M.cursor(m, rows)
  for i, r in ipairs(rows) do
    if r.key == m.sel then return i end
  end
  return 1
end

function M.selected(m)
  local rows = M.rows(m)
  return rows[M.cursor(m, rows)]
end

-- How many agents run, in one repository or in all.
function M.running(m, repo)
  local n = 0
  for key in pairs(m.st.assignments) do
    if M.agent_now(m, key) == "running" and (not repo or key:sub(1, #repo + 1) == repo .. "#") then n = n + 1 end
  end
  return n
end

function M.is_loading(m)
  local repo = M.source(m).repo
  return m.repos_loading or repo ~= nil and m.loading[repo.name] == true
end

function M.picker_options(p)
  local q = p.field.text:gsub("^%s+", ""):gsub("%s+$", "")
  if q == "" then return p.options end
  local hay, out = {}, {}
  for i, o in ipairs(p.options) do hay[i] = o.label .. " " .. (o.hint or "") end
  for i, mt in ipairs(text.find(q, hay)) do out[i] = p.options[mt.index] end
  return out
end

-- The usage plugins' outputs: Claude Code, Codex and Antigravity first.
function M.usage(m)
  local out = {}
  local function rank(o)
    for i, name in ipairs({ "claude", "codex", "antigravity" }) do
      if o.title:lower():sub(1, #name) == name then return i end
    end
    return 9
  end
  for _, p in ipairs(m.plugins) do
    local o = m.outputs[p.name]
    if o and o.kind == "usage" then out[#out + 1] = o end
  end
  return text.sort(out, function(a, b) return rank(a) < rank(b) end)
end

return M
