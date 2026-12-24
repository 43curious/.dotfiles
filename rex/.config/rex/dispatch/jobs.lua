-- Runs commands without freezing the block.
--
-- A block runs one callback at a time, so keys wait while rex.exec does, and
-- Rex stops what a callback started when the callback returns. So a short
-- shell leaves each command running in a process group of its own, with its
-- output in files, and a timer picks up the results.
--
-- M.spawn(block, fn) runs fn as a task. In a task:
--   M.run(argv[, opts])   runs a command and returns { ok, code, stdout, stderr }
--   M.all{ argv, ... }    runs several at once and returns their results
--   M.host(fn)            calls fn outside the task, for functions that wait,
--                         such as rex.exec, which fail inside a coroutine
local M = {}

local POLL = 0.08
local LAUNCH = [[
set -m
out=$1; shift
( "$@" >"$out.out" 2>"$out.err" </dev/null
  echo $? >"$out.tmp"; mv "$out.tmp" "$out.code" ) >/dev/null 2>&1 </dev/null &
echo $!]]

local HOME = rex.fs.home_dir()
local PATH = (rex.exec.login_path() or os.getenv("PATH") or "/usr/bin:/bin") .. ":" .. HOME .. "/.local/bin"

local function folder(block)
  local tmp = (os.getenv("TMPDIR") or "/tmp"):gsub("/$", "")
  return tmp .. "/rex-dispatch-" .. block.id:gsub("^block:", "")
end

local function start(block, cmd)
  local c = block.cache
  if not c.job_dir then
    c.job_dir = folder(block)
    rex.fs.mkdir(c.job_dir)
  end
  c.job_n = (c.job_n or 0) + 1
  -- The time keeps names apart from those of before a restart.
  local out = ("%s/%d-%d"):format(c.job_dir, math.floor(rex.time.now()), c.job_n)
  local argv = { "/bin/sh", "-c", LAUNCH, "sh", out }
  for _, a in ipairs(cmd.argv) do argv[#argv + 1] = a end
  local env = { PATH = PATH, REX_BLOCK = block.id }
  for k, v in pairs(cmd.env or {}) do env[k] = v end
  local r, err = rex.exec(argv, { env = env })
  local job = { out = out, name = cmd.argv[1], deadline = rex.time.now() + (cmd.timeout or 120) }
  if r and r.ok then
    job.pid = r.stdout:match("%d+")
  else
    job.result = { ok = false, code = -1, stdout = "", stderr = err or r.stderr }
  end
  return job
end

local function check(job)
  if job.result then return true end
  local code = rex.fs.read(job.out .. ".code")
  if code then
    code = tonumber(code:match("%d+")) or -1
    job.result = {
      ok = code == 0, code = code,
      stdout = rex.fs.read(job.out .. ".out") or "",
      stderr = rex.fs.read(job.out .. ".err") or "",
    }
  elseif rex.time.now() > job.deadline then
    if job.pid then rex.exec({ "/bin/kill", "-TERM", "--", "-" .. job.pid }) end
    job.result = { ok = false, code = -1, stdout = "", stderr = "timed out" }
  else
    return false
  end
  for _, ext in ipairs({ ".out", ".err", ".code" }) do
    if rex.fs.exists(job.out .. ext) then rex.fs.remove(job.out .. ext) end
  end
  return true
end

local poll

-- Runs a task until it waits for commands or ends.
local function advance(block, task, ...)
  local got = { coroutine.resume(task.co, ...) }
  while true do
    if not got[1] then
      rex.log("error", "dispatch: " .. tostring(got[2]))
      if task.failed then task.failed(tostring(got[2])) end
      return
    end
    if coroutine.status(task.co) == "dead" then return end
    local req = got[2]
    if req.cmds then
      task.jobs = {}
      for i, cmd in ipairs(req.cmds) do task.jobs[i] = start(block, cmd) end
      local tasks = block.cache.tasks
      tasks[#tasks + 1] = task
      if not block.cache.poller then
        block.cache.poller = block:every(POLL, function() poll(block) end)
      end
      return
    end
    got = { coroutine.resume(task.co, pcall(req.call)) }
  end
end

-- The same, then starts the tasks that it spawned, which can't start inside it.
local function resume(block, task, ...)
  local c = block.cache
  c.spawned = {}
  advance(block, task, ...)
  local spawned = c.spawned
  c.spawned = nil
  for _, t in ipairs(spawned) do resume(block, t) end
end

poll = function(block)
  local c = block.cache
  local waiting, ready = {}, {}
  for _, task in ipairs(c.tasks) do
    local done = true
    for _, job in ipairs(task.jobs) do done = check(job) and done end
    local list = done and ready or waiting
    list[#list + 1] = task
  end
  c.tasks = waiting
  for _, task in ipairs(ready) do
    local results = {}
    for i, job in ipairs(task.jobs) do results[i] = job.result end
    resume(block, task, results)
  end
  if #ready > 0 then block:redraw() end
  if #c.tasks == 0 and c.poller then
    c.poller:stop()
    c.poller = nil
  end
end

-- failed(message), optional, is called if fn raises an error.
function M.spawn(block, fn, failed)
  local c = block.cache
  local task = { co = coroutine.create(fn), failed = failed }
  c.tasks = c.tasks or {}
  if c.spawned then c.spawned[#c.spawned + 1] = task else resume(block, task) end
end

function M.all(cmds) return coroutine.yield({ cmds = cmds }) end

function M.run(argv, opts)
  opts = opts or {}
  return M.all({ { argv = argv, env = opts.env, timeout = opts.timeout } })[1]
end

function M.host(fn)
  local ok, a, b = coroutine.yield({ call = fn })
  if not ok then error(a, 0) end
  return a, b
end

-- The message of a failed command, as "gh: message".
function M.problem(argv, r)
  local msg = r.stderr:gsub("^%s+", ""):gsub("%s+$", "")
  return argv[1] .. ": " .. (msg ~= "" and msg or "exit status " .. r.code)
end

-- Runs a command and returns its output, or nil and the error message.
function M.output(argv, opts)
  local r = M.run(argv, opts)
  if r.ok then return r.stdout end
  return nil, M.problem(argv, r)
end

function M.clean(block)
  if block.cache.job_dir then rex.exec({ "/bin/rm", "-rf", block.cache.job_dir }) end
end

return M
