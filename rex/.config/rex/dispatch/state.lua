-- What Dispatch remembers, in ~/.local/state/dispatch/state.json. The file,
-- its format, and its lock are those of the dispatch command, so blocks and
-- terminals running it share agents, statuses, and filed items.
local M = {}

local dir = (os.getenv("XDG_STATE_HOME") or rex.fs.home_dir() .. "/.local/state") .. "/dispatch"
local path = dir .. "/state.json"

-- Holds the lock until its input closes, then puts the new state in place.
local HOLD = [[echo locked; read _; if [ -f "$1.tmp" ]; then mv "$1.tmp" "$1"; fi]]

-- Returns nil and a message if the file is there but can't be read, so that
-- a passing failure never replaces what it holds with nothing.
function M.read()
  local text, err = rex.fs.read(path)
  if not text and not err:find("not found", 1, true) then return nil, err end
  local s = text and rex.json.decode(text)
  if text and not s then return nil, path .. " is not valid JSON" end
  s = s or {}
  s.assignments = s.assignments or {}
  s.status = s.status or {}
  s.filed = s.filed or {}
  s.source = s.source or ""
  return s
end

-- Applies change to the state on disk under the lock. Returns the new state,
-- or nil and an error message.
function M.update(change)
  rex.fs.mkdir(dir)
  local said = ""
  local h, err = rex.exec.start(
    { "/usr/bin/lockf", "-k", "-t", "5", path .. ".lock", "/bin/sh", "-c", HOLD, "sh", path },
    { stdin = true, stdout = function(s) said = said .. s end })
  if not h then return nil, err end
  while said == "" do
    local r = h:wait(0.02)
    if r then return nil, "could not lock the state: " .. r.stderr end
  end
  local s, problem = M.read()
  if s then
    change(s)
    local ok
    ok, problem = rex.fs.write(path .. ".tmp", rex.json.encode(s, { indent = true }))
    if not ok then s = nil end
  end
  h:close_stdin()
  local r = h:wait(5)
  if s and not (r and r.ok) then s, problem = nil, "could not save the state" end
  return s, problem
end

return M
