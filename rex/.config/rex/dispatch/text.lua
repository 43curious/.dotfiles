-- Styled lines, fuzzy matching, and times.
--
-- A line is a list of pieces, each a string or { string, style }.
local M = {}

local style = rex.tui.style
-- Palette colors, so blocks follow the terminal's theme.
M.dim = style{ fg = "bright_black" }
M.bold = style{ bold = true }
M.accent = style{ fg = "cyan" }
M.title = style{ fg = "cyan", bold = true }
M.err = style{ fg = "red" }
M.green = style{ fg = "green" }
M.yellow = style{ fg = "yellow" }
M.magenta = style{ fg = "magenta" }
M.here = style{ fg = "yellow", bold = true }
M.review = style{ fg = "green", bold = true }
M.hit = style{ fg = "yellow", underline = true }
M.hit_bold = style{ fg = "yellow", underline = true, bold = true }

local width = rex.text.width

function M.width(line)
  local n = 0
  for _, p in ipairs(line) do n = n + width(type(p) == "table" and p[1] or p) end
  return n
end

-- Adds the pieces of the other lines to line, and returns it.
function M.add(line, ...)
  for _, other in ipairs({ ... }) do
    for _, p in ipairs(other) do line[#line + 1] = p end
  end
  return line
end

-- Cuts text to w cells, ending in "…" if it was longer.
function M.clip(text, w)
  if width(text) <= w then return text end
  if w <= 0 then return "" end
  return rex.text.truncate(text, w - 1) .. "…"
end

-- The same for a line.
function M.cut(line, w)
  if M.width(line) <= w then return line end
  if w <= 0 then return {} end
  local out, left = {}, w - 1
  for _, p in ipairs(line) do
    local text, st = p, nil
    if type(p) == "table" then text, st = p[1], p[2] end
    local n = width(text)
    if n > left then
      text = rex.text.truncate(text, left) .. "…"
      out[#out + 1] = st and { text, st } or text
      return out
    end
    out[#out + 1] = p
    left = left - n
  end
  return out
end

function M.print(frame, x, y, line)
  if #line == 0 then return end
  local spans = {}
  for i, p in ipairs(line) do
    spans[i] = type(p) == "table" and (p[2] and p[2](p[1]) or p[1]) or p
  end
  frame:print(x, y, unpack(spans))
end

-- A frame for part of a frame. x and y count from 1.
function M.region(frame, x, y, w, h)
  local _
  if y > 1 then _, frame = frame:cut_top(y - 1) end
  frame = frame:cut_top(h)
  if x > 1 then _, frame = frame:cut_left(x - 1) end
  return (frame:cut_left(w))
end

function M.wrap(text, w)
  if w <= 0 then return {} end
  return rex.text.wrap((text:gsub("\t", "    ")), w)
end

-- ---- Fuzzy search

local function is_upper(r) return r >= 65 and r <= 90 or r >= 0xC0 and r <= 0xDE and r ~= 0xD7 end
local function is_lower(r) return r >= 97 and r <= 122 or r >= 0xDF and r <= 0xFF and r ~= 0xF7 end
local function is_word(r)
  return is_upper(r) or is_lower(r) or r >= 48 and r <= 57 or r >= 0x100 and (r < 0x2000 or r > 0x2BFF)
end
local function lower(r) return is_upper(r) and r + 32 or r end

-- Lowercases accented Latin letters too, which string.lower leaves alone.
function M.lower(s)
  s = s:lower()
  if not s:find("\195", 1, true) then return s end
  return (s:gsub("\195([\128-\158])", function(b)
    return b ~= "\151" and "\195" .. string.char(b:byte() + 32) or nil
  end))
end

-- Matches pat, a list of lowercase letters, in order in s. It tries every
-- place the first letter occurs and keeps the best. Returns the score and the
-- byte offsets of the matched letters, or nil.
local function match(pat, s)
  if #pat == 0 then return 0, {} end
  local rs, at, starts, prev = {}, {}, {}, 32
  for pos, r in utf8.codes(s) do
    local i = #rs + 1
    rs[i], at[i] = lower(r), pos
    starts[i] = not is_word(prev) or is_lower(prev) and is_upper(r)
    prev = r
  end
  local best, best_hits
  for first = 1, #rs do
    if rs[first] == pat[1] then
      local score, hits = starts[first] and 10 or 0, { at[first] }
      local last, p = first, 2
      for j = first + 1, #rs do
        if p > #pat then break end
        if rs[j] == pat[p] then
          if j == last + 1 then score = score + 8
          elseif starts[j] then score = score + 6
          else score = score - math.min(j - last, 10) end
          hits[#hits + 1] = at[j]
          last, p = j, p + 1
        end
      end
      if p > #pat then
        score = score - math.floor((first - 1) / 8) -- earlier is a little better
        if not best or score > best then best, best_hits = score, hits end
      end
    end
  end
  return best, best_hits
end

-- Sorts by cmp and keeps the order of equal items, which table.sort doesn't.
function M.sort(list, before)
  local at = {}
  for i, v in ipairs(list) do at[v] = i end
  table.sort(list, function(a, b)
    if before(a, b) then return true end
    if before(b, a) then return false end
    return at[a] < at[b]
  end)
  return list
end

-- The candidates that match, best first, as { index, score, hits }, where
-- hits is the set of matched byte offsets.
function M.find(pattern, candidates)
  local pat = {}
  for _, r in utf8.codes((pattern:gsub("%s", ""))) do pat[#pat + 1] = lower(r) end
  local out = {}
  for i, s in ipairs(candidates) do
    local score, hits = match(pat, s)
    if score then
      local set = {}
      for _, b in ipairs(hits) do set[b] = true end
      out[#out + 1] = { index = i, score = score, hits = set }
    end
  end
  return M.sort(out, function(a, b) return a.score > b.score end)
end

-- text as a line with the matched letters highlighted.
function M.highlight(text, hits, base)
  if not hits or not next(hits) then return { { text, base } } end
  local hit = base == M.bold and M.hit_bold or M.hit
  local line, run, on = {}, "", false
  for pos, r in utf8.codes(text) do
    local h = hits[pos] or false
    if h ~= on then
      if run ~= "" then line[#line + 1] = { run, on and hit or base } end
      run, on = "", h
    end
    run = run .. utf8.char(r)
  end
  line[#line + 1] = { run, on and hit or base }
  return line
end

-- ---- Times, in Unix seconds

-- Reads an RFC 3339 time, or Unix seconds or milliseconds.
function M.time(v)
  local n = tonumber(v)
  if n then return n > 1e12 and n / 1000 or n end
  return type(v) == "string" and v ~= "" and rex.time.parse(v) or nil
end

local DAY = 86400
local function short(s)
  if s < 60 then return "now" end
  for _, u in ipairs({ { 3600, 60, "m" }, { DAY, 3600, "h" }, { 14 * DAY, DAY, "d" }, { 60 * DAY, 7 * DAY, "w" } }) do
    if s < u[1] then return math.floor(s / u[2]) .. u[3] end
  end
  return math.floor(s / DAY / 30) .. "mo"
end

function M.ago(t) return t and short(rex.time.now() - t) or "" end
function M.ago_text(t)
  local a = M.ago(t)
  return a == "now" and "just now" or a .. " ago"
end
function M.until_text(t) return t and short(t - rex.time.now()) or "?" end

local HOME = rex.fs.home_dir()
function M.tilde(p)
  if p and p:sub(1, #HOME) == HOME then return "~" .. p:sub(#HOME + 1) end
  return p or ""
end

return M
