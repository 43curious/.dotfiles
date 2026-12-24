-- Draws a Dispatch block: the top line, the search, the list, the description
-- of the selected row, the key hints, and the pickers over them.
local data = require("dispatch.data")
local model = require("dispatch.model")
local text = require("dispatch.text")

local M = {}
local CHROME = 4 -- top line, search, divider, footer
local SEP = { " · ", text.dim }

local add, width = text.add, text.width

local function join(items, sep)
  local line = {}
  for i, item in ipairs(items) do
    if i > 1 then line[#line + 1] = sep end
    add(line, item)
  end
  return line
end

-- Draws left, and right against the right edge but for a margin of one.
local function spread(frame, y, left, right)
  text.print(frame, 1, y, left)
  text.print(frame, frame.width - width(right), y, right)
end

-- The first row to show so that cur, counted from 0, is within h rows.
local function scroll_top(cur, top, h)
  if h <= 0 or cur < top then return cur end
  return cur >= top + h and cur - h + 1 or top
end

local function left_style(left)
  return left < 20 and text.err or left < 50 and text.yellow or text.green
end

-- For each plan, the share left of its tightest limit.
local function usage_summary(m)
  local parts = {}
  for i, o in ipairs(model.usage(m)) do
    local left = 100
    for _, g in ipairs(o.gauges) do left = math.min(left, math.max(0, 100 - (g.percent or 0))) end
    parts[i] = { { (o.title:lower():match("%S+") or "?") .. " ", text.dim },
      (o.error or #o.gauges == 0) and { "!", text.err } or { ("%.0f%%"):format(left), left_style(left) } }
  end
  return join(parts, "  ")
end

local function draw_top(m, frame, rows, cur)
  local src, all, at = model.source(m), model.sources(m)
  local what = m.search.text:sub(1, 1) == "@" and "projects" or src.feed and "messages" or "issues"
  local where = src.feed and "feed" or src.repo and (src.repo.dir and text.tilde(src.repo.dir) or "not cloned")
  local count = model.is_loading(m) and "loading…" or ("%d/%d %s"):format(math.min(cur, #rows), #rows, what)
  local head = { " ", { "dispatch", text.title }, SEP, { src.label, text.here },
    { (" %d/%d"):format(#all > 0 and at or 0, #all), text.dim }, SEP, { count, text.dim } }
  local n = model.running(m)
  if n > 0 then add(head, { SEP, { ("● %d agent%s"):format(n, n == 1 and "" or "s"), text.yellow } }) end
  -- Narrow blocks give up the path first, then the usage.
  local usage = usage_summary(m)
  local long = where and add({}, head, { SEP, { where, text.dim } }) or head
  local room = frame.width - width(usage) - 3
  if width(long) <= room then return spread(frame, 1, long, usage) end
  if width(head) <= room then return spread(frame, 1, head, usage) end
  text.print(frame, 1, 1, head)
end

local function draw_field(frame, field, hint, active)
  text.print(frame, 1, 1, { "› " })
  if active then text.region(frame, 3, 1, frame.width - 2, 1):field(field) else frame:print(3, 1, field.text) end
  if field.text == "" then text.print(frame, 3, 1, { { hint, text.dim } }) end
end

-- ---- The list

local function badge(m, key)
  local a, now = m.st.assignments[key], model.agent_now(m, key)
  if now == "exited" then return { "✓ " .. a.agent, text.green } end
  if now == "gone" then return { "○ " .. a.agent, text.dim } end
  return { "● " .. a.agent, text.yellow }
end

local function draw_project(m, frame, y, r, selected, id_w)
  local name = text.highlight(r.id, r.hits, selected and text.bold or nil)
  local left = add({ selected and { "▌ ", text.accent } or "  " }, r.feed and { { "◆ ", text.dim } } or {}, name,
    { (" "):rep(math.max(1, id_w + 2 - rex.text.width(r.id))) })
  local right = {}
  if r.repo then
    local n = model.running(m, r.repo.name)
    if n > 0 then right[1] = { "● " .. n .. "  ", text.yellow } end
    local issues = m.issues[r.repo.name]
    if issues then right[#right + 1] = { #issues .. " open", text.dim } end
  end
  left[#left + 1] = { text.clip(r.title, frame.width - width(left) - width(right) - 3), text.dim }
  spread(frame, y, left, right)
end

local function draw_row(m, frame, y, r, selected, id_w)
  local left = {
    selected and { "▌ ", text.accent } or "  ",
    { rex.text.pad(text.clip(r.id, id_w), id_w) .. " ", selected and text.accent or text.dim },
    { rex.text.pad(r.status, 11) .. " ", model.STATUS[r.status].style },
  }
  local right = {}
  if r.in_body then right[1] = { "in text ", text.dim } end
  if m.st.assignments[r.key] then add(right, { badge(m, r.key), " " }) end
  right[#right + 1] = { ("%3s"):format(text.ago(r.time)), text.dim }
  local room = frame.width - width(left) - width(right) - 2
  local title = text.highlight((r.title:gsub("\n", " ")), r.hits, selected and text.bold or nil)
  spread(frame, y, add(left, text.cut(title, room)), right)
end

local function draw_list(m, frame, rows, cur)
  local src, y = model.source(m), 0
  local problems = { m.repos_err or false, src.repo and m.issues_err[src.repo.name] or false,
    src.feed and src.feed.error or false }
  for _, problem in ipairs(problems) do
    if problem then
      y = y + 1
      text.print(frame, 3, y, { { (problem:gsub("%s*\n%s*", " ")), text.err } })
    end
  end
  if #rows == 0 and y == 0 and not model.is_loading(m) then
    local none = m.search.text ~= "" and "nothing matches" or src.feed and "no messages" or "no open issues"
    text.print(frame, 3, 1, { { none, text.dim } })
  end
  local id_w, h = 0, frame.height - y
  for _, r in ipairs(rows) do id_w = math.max(id_w, rex.text.width(r.id)) end
  id_w = math.min(id_w, 18)
  m.top = scroll_top(cur - 1, math.min(m.top, math.max(0, #rows - h)), h)
  for i = m.top + 1, math.min(#rows, m.top + h) do
    y = y + 1
    local draw = rows[i].proj and draw_project or draw_row
    draw(m, frame, y, rows[i], i == cur, id_w)
  end
end

-- ---- The description

-- Headings turn bold and bullets round; the rest stays as it is.
local function markdown(lines, body, w)
  local in_code = false
  for l in (body .. "\n"):gmatch("([^\n]*)\n") do
    local t, st = l:match("^%s*(.*)$"), nil
    if t:sub(1, 3) == "```" then
      in_code = not in_code
    elseif in_code then
      lines[#lines + 1] = { { text.clip(l:gsub("\t", "    "), w), text.dim } }
    else
      if t:sub(1, 1) == "#" then
        l, st = t:gsub("^#+%s*", ""), text.bold
      elseif t:match("^[-*] ") then
        l = l:gsub("[-*] ", "• ", 1)
      end
      for _, part in ipairs(text.wrap(l, w)) do lines[#lines + 1] = { { part, st } } end
    end
  end
end

local function wrapped(lines, s, w, st)
  for _, part in ipairs(text.wrap(s, w)) do lines[#lines + 1] = { { part, st } } end
end

-- Joins items with " · ", starting a new line when one doesn't fit.
local function wrapped_items(lines, items, w)
  local line = {}
  for _, item in ipairs(items) do
    if #line > 0 and width(line) + 3 + width(item) > w then
      lines[#lines + 1], line = line, {}
    end
    if #line > 0 then line[#line + 1] = SEP end
    add(line, item)
  end
  lines[#lines + 1] = line
end

local function project_lines(r, w)
  local lines = { { { r.id, text.here } } }
  if r.repo then lines[2] = { { r.repo.name, text.dim } } end
  if r.body ~= "" then wrapped(lines, r.body, w) end
  add(lines, { {}, { { r.title, text.dim } } })
  if r.time then lines[#lines + 1] = { { "pushed " .. text.ago_text(r.time), text.dim } } end
  return add(lines, { {}, { { "enter to switch", text.dim } } })
end

local STATE_TEXT = { running = "running", exited = "finished", gone = "pane closed" }

local function row_lines(m, r, w)
  local lines = { { { r.id, text.accent } } }
  wrapped(lines, r.title, w, text.bold)

  local items = { { { r.status, model.STATUS[r.status].style } } }
  local function item(s, st) items[#items + 1] = { { s, st } } end
  if r.issue then
    for _, l in ipairs(r.issue.labels) do item(l.name, text.accent) end
    if #r.issue.assignees == 0 then item("Unassigned", text.dim) end
    for _, a in ipairs(r.issue.assignees) do item("@" .. a.login) end
  end
  if r.repo then item(data.short(r.repo.name), text.dim) end
  item(r.issue and "by " .. r.issue.author .. ", updated " .. text.ago_text(r.time) or r.feed, text.dim)
  wrapped_items(lines, items, w)

  for _, pr in ipairs(r.issue and r.issue.prs or {}) do
    lines[#lines + 1] = { { "PR #" .. pr.number .. " ", text.green }, { pr.url or "", text.dim } }
  end
  if m.st.filed[r.key] then lines[#lines + 1] = { { "filed as ", text.dim }, m.st.filed[r.key] } end
  local a = m.st.assignments[r.key]
  if a then
    lines[#lines + 1] = { badge(m, r.key), " " .. (STATE_TEXT[model.agent_now(m, r.key)] or "…") .. " in ",
      { a.label or "", text.bold },
      { ", started " .. text.ago_text(text.time(a.started)) .. " in " .. text.tilde(a.dir), text.dim } }
    if (a.branch or "") ~= "" then lines[#lines + 1] = { { "on branch ", text.dim }, { a.branch, text.accent } } end
  end
  lines[#lines + 1] = {}
  if r.item then
    local when = r.time and os.date(" on %Y-%m-%d %H:%M", r.time) or ""
    add(lines, { { { ("From %s, posted by %s%s."):format(r.feed, r.id, when), text.dim } }, { { "───", text.dim } } })
  end
  local body = r.body:gsub("\r", ""):gsub("^%s*\n", ""):gsub("%s+$", "")
  if body == "" then
    lines[#lines + 1] = { { "no description", text.dim } }
  else
    markdown(lines, body, w)
  end
  return lines
end

local function draw_description(m, frame, r)
  local w, h = frame.width - 3, frame.height -- margin and scrollbar
  m.desc_h = h
  if not r or h <= 0 then return end
  local lines = r.proj and project_lines(r, w) or row_lines(m, r, w)
  local hidden = math.max(0, #lines - h)
  m.scroll = math.max(0, math.min(m.scroll, hidden))
  for i = 1, math.min(h, #lines) do text.print(frame, 2, i, text.cut(lines[m.scroll + i], w)) end
  if hidden > 0 then
    local thumb = math.max(1, math.floor(h * h / #lines))
    local at = math.floor(m.scroll * (h - thumb) / hidden)
    for i = 0, h - 1 do
      local on = i >= at and i < at + thumb
      text.print(frame, frame.width, i + 1, { on and { "┃", text.accent } or { "│", text.dim } })
    end
  end
end

local function draw_footer(m, frame, r)
  local keys = "enter pick · ^s status · ^t take · ^o jump · ^b browser · tab or @ project · ^l usage · esc close"
  if r and r.item then
    keys = "enter send to agent · ^f file issue · ^s status · ^b open · tab or @ project · ^l usage · esc close"
  elseif r and r.proj then
    keys = "enter switch · ↑↓ move · esc back"
  end
  if m.modal then keys = "type to filter · ↑↓ move · enter choose · esc cancel" end
  local line = { " " }
  if m.status then
    line[2] = { (m.status:gsub("%s*\n%s*", " ")), m.is_err and text.err or text.accent }
    line[3] = "   "
  end
  local room = frame.width - width(line)
  if room > 10 then line[#line + 1] = { text.clip(keys, room), text.dim } end
  text.print(frame, 1, frame.height, line)
end

-- ---- Boxes over the rest

-- Draws a rounded box and returns the frame inside it.
local function box(frame, title, w, h)
  w, h = math.min(w, frame.width), math.min(h, frame.height)
  local x = math.max(0, math.floor((frame.width - w) / 2)) + 1
  local y = math.max(0, math.floor((frame.height - h) / 3)) + 1
  local f = text.region(frame, x, y, w, h)
  f:fill()
  title = text.clip(title, w - 6)
  text.print(f, 1, 1, { { "╭─ ", text.accent }, { title, text.bold },
    { " " .. ("─"):rep(math.max(0, w - 5 - rex.text.width(title))) .. "╮", text.accent } })
  for i = 2, h - 1 do
    text.print(f, 1, i, { { "│", text.accent } })
    text.print(f, w, i, { { "│", text.accent } })
  end
  text.print(f, 1, h, { { "╰" .. ("─"):rep(w - 2) .. "╯", text.accent } })
  return text.region(f, 3, 2, w - 4, h - 2)
end

local function draw_picker(m, frame)
  local p = m.modal
  local w = math.max(40, rex.text.width(p.title) + 8)
  for _, o in ipairs(p.options) do
    w = math.max(w, rex.text.width(o.label) + rex.text.width(o.hint or "") + 8)
  end
  w = math.min(w, frame.width - 4)
  local shown = model.picker_options(p)
  local most = math.max(1, math.min(12, frame.height - 8))
  local rows = math.min(most, math.max(1, #shown))
  local inner = box(frame, p.title, w, rows + 4)
  draw_field(inner, p.field, "type to filter", true)
  if #shown == 0 then text.print(inner, 3, 3, { { "nothing matches", text.dim } }) end
  local first = math.max(0, p.cur - most)
  for i = 1, math.min(rows, #shown - first) do
    local o, on = shown[first + i], first + i == p.cur
    local line = { on and { "▌ ", text.accent } or "  ", { o.label, o.style or on and text.bold or nil } }
    if (o.hint or "") ~= "" then add(line, { "  ", { o.hint, text.dim } }) end
    text.print(inner, 1, i + 2, text.cut(line, inner.width))
  end
end

-- The share left as a battery: "5h    ▰▰▰▰▱▱  58%  resets in 2h".
local function gauge(g, w)
  local left = math.max(0, math.min(100, 100 - (g.percent or 0)))
  local bar = math.max(4, w - 26)
  local full = math.floor(left / 100 * bar + 0.5)
  return { rex.text.pad(rex.text.truncate(g.label or "", 5), 5) .. " ", { ("▰"):rep(full), left_style(left) },
    { ("▱"):rep(bar - full), text.dim }, (" %4.0f%%  "):format(left),
    { g.resets and "resets in " .. text.until_text(g.resets) or "", text.dim } }
end

local function draw_usage(m, frame)
  local w, lines = math.min(62, frame.width - 4), {}
  for _, o in ipairs(model.usage(m)) do
    if #lines > 0 then lines[#lines + 1] = {} end
    lines[#lines + 1] = { { o.title, text.bold } }
    if o.error then lines[#lines + 1] = { { o.error, text.err } } end
    local group, detail = "", nil
    for _, g in ipairs(o.gauges) do
      if (g.group or "") ~= group then
        group = g.group or ""
        lines[#lines + 1] = { { group, text.dim } }
      end
      lines[#lines + 1] = gauge(g, w - 4)
      if (g.detail or "") ~= "" then detail = detail or g.detail end
    end
    if detail then lines[#lines + 1] = { { detail, text.dim } } end
  end
  if #lines == 0 then
    lines[1] = { { "no usage plugins in " .. text.tilde(data.cfg.plugins_dir), text.dim } }
  end
  add(lines, { {}, { { "any key to close", text.dim } } })
  local inner = box(frame, "Usage left", w, #lines + 2)
  for i, line in ipairs(lines) do text.print(inner, 1, i, text.cut(line, inner.width)) end
end

function M.draw(m, frame)
  local w, h = frame.width, frame.height
  if w < 20 or h < 8 then return frame:print(1, 1, "dispatch needs more room") end
  local rows = model.rows(m)
  local cur = model.cursor(m, rows)
  local body = h - CHROME
  local list_h = math.max(3, math.min(math.floor(body * 45 / 100), #rows))
  draw_top(m, frame, rows, cur)
  draw_field(text.region(frame, 2, 2, w - 1, 1), m.search, "fuzzy search issues · @ to switch project",
    not m.modal and not m.show_usage)
  draw_list(m, text.region(frame, 1, 3, w, list_h), rows, cur)
  text.print(frame, 1, 3 + list_h, { { ("─"):rep(w), text.dim } })
  draw_description(m, text.region(frame, 1, 4 + list_h, w, body - list_h), rows[cur])
  draw_footer(m, frame, rows[cur])
  if m.modal then draw_picker(m, frame) elseif m.show_usage then draw_usage(m, frame) end
end

return M
