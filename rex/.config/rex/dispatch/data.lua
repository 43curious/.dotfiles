-- Where Dispatch's data comes from: gh, git, the plugins, and the rex command.
-- Functions that run commands work only in a task; see jobs.lua.
local jobs = require("dispatch.jobs")
local text = require("dispatch.text")

local M = {}
local HOME = rex.fs.home_dir()

local function expand(p)
  if p == "~" or p:sub(1, 2) == "~/" then return HOME .. p:sub(2) end
  return p
end

local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end

local function base(path) return path:match("([^/]+)/*$") or path end
M.short = base -- the name of an owner/name repository

local function fill(template, vars)
  return (template:gsub("{(%w+)}", vars))
end

-- ---- Settings, from rex.plugin in init.lua. All are optional.

local set = rex.settings or {}
local cfg = {
  repos = set.repos or {},
  workspaces = {},
  worktrees = set.worktrees ~= false,
  worktrees_dir = expand(set.worktrees_dir or os.getenv("REX_WORKTREES") or "~/.rex/worktrees"),
  label = set.label,
  issue_limit = set.issue_limit or 100,
  agents = set.agents,
  plugins = set.plugins or {},
  plugins_dir = (os.getenv("DISPATCH_CONFIG_DIR")
    or (os.getenv("XDG_CONFIG_HOME") or HOME .. "/.config") .. "/dispatch") .. "/plugins",
  prompt = set.prompt or [[
Work on GitHub issue {repo}#{number}: {title}
{url}

{body}

Read the discussion with `gh issue view {number} -R {repo} --comments` before you start.]],
}
for i, w in ipairs(set.workspaces or { "~/Dev", "~" }) do cfg.workspaces[i] = expand(w) end
M.cfg = cfg

local AGENTS = {
  { name = "claude", command = { "claude", "{prompt}" } },
  { name = "codex", command = { "codex", "{prompt}" } },
  { name = "antigravity", command = { "agy", "-i", "{prompt}" } },
}

-- The agents in the settings, or those installed.
function M.agents()
  if cfg.agents then return cfg.agents end
  local r = jobs.run({ "/bin/sh", "-c",
    'for a; do command -v "$a" >/dev/null && echo "$a"; done; true', "sh", "claude", "codex", "agy" })
  local found, out = {}, {}
  for name in r.stdout:gmatch("%S+") do found[name] = true end
  for _, a in ipairs(AGENTS) do
    if found[a.command[1]] then out[#out + 1] = a end
  end
  return out
end

-- ---- Repositories and issues

local function repo_from_remote(url)
  url = trim(url):gsub("%.git$", "")
  for _, p in ipairs({ "git@github.com:", "https://github.com/", "ssh://git@github.com/" }) do
    if url:sub(1, #p) == p then return url:sub(#p + 1) end
  end
end

-- Prints the folder, remote, and last commit time of each checkout.
local SCAN = [[
for ws; do for d in "$ws"/.[!.]*/ "$ws"/*/; do
  d=${d%/}
  [ -e "$d/.git" ] && [ ! -L "$d" ] || continue
  url=$(git -C "$d" remote get-url origin 2>/dev/null) || continue
  printf '%s\t%s\t%s\n' "$d" "$url" "$(git -C "$d" log -1 --format=%ct 2>/dev/null)"
done; done; true]]

-- The same for the main checkout of the repository that $1 is in.
local HERE = [[
main=$(git -C "$1" rev-parse --path-format=absolute --git-common-dir) || exit 1
[ "$(basename "$main")" = .git ] && main=$(dirname "$main")
url=$(git -C "$main" remote get-url origin) || exit 1
printf '%s\t%s\t%s\n' "$main" "$url" "$(git -C "$main" log -1 --format=%ct)"]]

local function checkouts(out)
  local list = {}
  for dir, url, at in out:gmatch("([^\t\n]*)\t([^\t\n]*)\t([^\t\n]*)\n") do
    local name = repo_from_remote(url)
    if name then list[#list + 1] = { name = name, dir = dir, pushed = tonumber(at) } end
  end
  return list
end

function M.repo_at(dir)
  local r = jobs.run({ "/bin/sh", "-c", HERE, "sh", expand(dir) })
  return r.ok and checkouts(r.stdout)[1] or nil
end

-- Your repositories, most recently pushed first: { name, description, pushed, dir }.
function M.repos()
  local scan = { argv = { "/bin/sh", "-c", SCAN, "sh", unpack(cfg.workspaces) } }
  local list = { argv = { "gh", "repo", "list", "--limit", "40", "--no-archived",
    "--json", "nameWithOwner,description,pushedAt" } }
  local fixed = #cfg.repos > 0
  local got = jobs.all(fixed and { scan } or { scan, list })
  local repos, by_name = {}, {}
  if fixed then
    for _, name in ipairs(cfg.repos) do repos[#repos + 1] = { name = name } end
  else
    if not got[2].ok then return nil, jobs.problem(list.argv, got[2]) end
    for _, r in ipairs(rex.json.decode(got[2].stdout) or {}) do
      repos[#repos + 1] = { name = r.nameWithOwner, description = r.description, pushed = text.time(r.pushedAt) }
    end
  end
  for _, r in ipairs(repos) do by_name[r.name:lower()] = r end
  -- Add checkouts of repositories gh did not list, such as an organization's.
  for _, c in ipairs(checkouts(got[1].stdout)) do
    local r = by_name[c.name:lower()]
    if r then
      r.dir = r.dir or c.dir
    elseif not fixed then
      by_name[c.name:lower()] = c
      repos[#repos + 1] = c
    end
  end
  if not fixed then text.sort(repos, function(a, b) return (a.pushed or 0) > (b.pushed or 0) end) end
  return repos
end

function M.issues(repo)
  local out, err = jobs.output({ "gh", "issue", "list", "-R", repo, "--state", "open",
    "--limit", tostring(cfg.issue_limit), "--json",
    "number,title,body,url,updatedAt,author,labels,assignees,closedByPullRequestsReferences" })
  if not out then return nil, err end
  local list, problem = rex.json.decode(out)
  if not list then return nil, "gh: " .. tostring(problem) end
  for _, is in ipairs(list) do
    is.updated = text.time(is.updatedAt)
    is.prs = is.closedByPullRequestsReferences or {}
    is.body = is.body or ""
    is.author = is.author and is.author.login or "?"
  end
  return list
end

function M.me()
  return trim(jobs.output({ "gh", "api", "user", "--jq", ".login" }) or "")
end

-- Runs gh issue VERB NUMBER -R REPO ARGS. Returns nil and a message if it fails.
function M.edit(verb, repo, number, ...)
  return jobs.output({ "gh", "issue", verb, tostring(number), "-R", repo, ... })
end

-- Files an issue and returns its URL.
function M.file(repo, title, body)
  local out, err = jobs.output({ "gh", "issue", "create", "-R", repo, "--title", title, "--body", body })
  return out and trim(out):match("[^\n]*$"), err
end

-- ---- Plugins: executables that print a usage panel or a feed as JSON

local function seconds(v)
  if type(v) ~= "string" then return v end
  local n, unit = v:match("^([%d.]+)([smh])$")
  return n and tonumber(n) * ({ s = 1, m = 60, h = 3600 })[unit]
end

function M.plugins()
  local list, by_name = {}, {}
  local function add(p)
    by_name[p.name] = p
    list[#list + 1] = p
  end
  for _, e in ipairs(rex.fs.exists(cfg.plugins_dir) and rex.fs.list(cfg.plugins_dir) or {}) do
    local path = cfg.plugins_dir .. "/" .. e.name
    local st = rex.fs.stat(path)
    if st and st.kind == "file" and st.executable and e.name:sub(1, 1) ~= "." then
      add({ name = (e.name:gsub("%.[^.]*$", "")), command = { path } })
    end
  end
  for _, s in ipairs(cfg.plugins) do
    if not by_name[s.name] and s.command then add({ name = s.name }) end
    local p = by_name[s.name]
    if p then
      p.disabled, p.env, p.interval = s.disabled, s.env, seconds(s.interval)
      if s.command then
        p.command = {}
        for i, a in ipairs(s.command) do p.command[i] = expand(a) end
      end
    end
  end
  local out = {}
  for _, p in ipairs(list) do
    p.interval = p.interval and p.interval > 0 and p.interval or 120
    if not p.disabled then out[#out + 1] = p end
  end
  return text.sort(out, function(a, b) return a.name < b.name end)
end

-- Runs a plugin and returns { kind, title, error, gauges, items }.
function M.run_plugin(p)
  local env = {}
  for k, v in pairs(p.env or {}) do
    local function var(name) return os.getenv(name) or "" end
    env[k] = tostring(v):gsub("%${([%w_]+)}", var):gsub("%$([%w_]+)", var)
  end
  local r = jobs.run(p.command, { env = env, timeout = 30 })
  local o = rex.json.decode(r.stdout)
  if type(o) ~= "table" then
    local msg = trim(r.stderr):match("[^\n]*$")
    o = { error = msg ~= "" and msg or "it printed no valid JSON" }
  end
  o.title = o.title and o.title ~= "" and o.title or p.name
  o.gauges, o.items = o.gauges or {}, o.items or {}
  if o.error == "" then o.error = nil end
  for _, g in ipairs(o.gauges) do g.resets = text.time(g.resets_at) end
  for _, it in ipairs(o.items) do
    it.at = text.time(it.time)
    it.title, it.subtitle, it.body, it.url = it.title or "", it.subtitle or "", it.body or "", it.url or ""
  end
  return o
end

-- ---- Rex. A block can reach only its own session through the Lua API, so
-- agents in other sessions go through the rex command.

function M.sessions()
  local out, err = jobs.output({ "rex", "ls", "--json" })
  if not out then return nil, err end
  return (rex.json.decode(out) or {}).sessions or {}
end

-- Prints one line of JSON for each SESSION BLOCK pair, or "gone".
local STATES = [[
while [ $# -gt 1 ]; do
  rex block call -s "$1" -b "$2" process 2>/dev/null | tr -d '\n' | grep . || echo gone
  shift 2
done; true]]

-- What each agent's pane is doing: "running", "exited", or "gone", by key.
function M.agent_states(assignments)
  local keys, argv, states = {}, { "/bin/sh", "-c", STATES, "sh" }, {}
  for key, a in pairs(assignments) do
    if (a.block_id or "") ~= "" and (a.session_id or "") ~= "" then
      keys[#keys + 1] = key
      argv[#argv + 1] = a.session_id
      argv[#argv + 1] = a.block_id
    end
  end
  if #keys == 0 then return states end
  local r = jobs.run(argv, { timeout = 30 })
  local i = 0
  for line in r.stdout:gmatch("[^\n]+") do
    i = i + 1
    local p = line ~= "gone" and rex.json.decode(line)
    if keys[i] then
      states[keys[i]] = { block = assignments[keys[i]].block_id,
        now = not p and "gone" or p.last_exit and "exited" or "running" }
    end
  end
  return states
end

function M.jump(a)
  local argv = { "rex", "do", "session.select", "session_id=" .. a.session_id }
  if (a.window_id or "") ~= "" then argv[#argv + 1] = "window_id=" .. a.window_id end
  return jobs.output(argv)
end

function M.open(url) return jobs.output({ "rex", "open", url }) end

-- ---- Handing an issue to an agent

local function branch_name(prefix, title)
  local words = {}
  for w in title:lower():gmatch("[a-z0-9]+") do
    if #words == 4 then break end
    words[#words + 1] = w
  end
  return #words > 0 and prefix .. "-" .. table.concat(words, "-") or prefix
end

-- What a new branch starts from: the local copy of the remote's default
-- branch, or the remote's, or HEAD.
local function base_ref(dir)
  local out = jobs.output({ "git", "-C", dir, "symbolic-ref", "--short", "-q", "refs/remotes/origin/HEAD" })
  local remote = trim(out or "")
  if remote == "" then return "HEAD" end
  local here = remote:gsub("^origin/", "")
  local r = jobs.run({ "git", "-C", dir, "rev-parse", "--verify", "--quiet", "refs/heads/" .. here })
  return r.ok and here or remote
end

-- A folder to run an agent in, and its branch when it is a worktree. Clones
-- the repository if there is no checkout.
local function checkout(repo, branch)
  local dir = repo.dir
  if not dir then
    dir = cfg.workspaces[1] .. "/" .. base(repo.name)
    if not rex.fs.exists(dir) then
      local ok, err = jobs.output({ "gh", "repo", "clone", repo.name, dir }, { timeout = 1800 })
      if not ok then return nil, err end
    end
  end
  if not cfg.worktrees then return dir end
  -- An earlier run may have made the worktree already.
  local list = jobs.output({ "git", "-C", dir, "worktree", "list", "--porcelain" }) or ""
  local path
  for line in list:gmatch("[^\n]+") do
    path = line:match("^worktree (.*)") or path
    if line == "branch refs/heads/" .. branch then return path, branch end
  end
  local wt = cfg.worktrees_dir .. "/" .. base(dir) .. "/" .. branch
  local argv = { "git", "-C", dir, "worktree", "add" }
  if jobs.run({ "git", "-C", dir, "rev-parse", "--verify", "--quiet", "refs/heads/" .. branch }).ok then
    argv[6], argv[7] = wt, branch
  else
    argv[6], argv[7], argv[8], argv[9] = "-b", branch, wt, base_ref(dir)
  end
  local ok, err = jobs.output(argv, { timeout = 600 })
  if not ok then return nil, err end
  return wt, branch
end

-- Starts agent on a row, in a new tab of session, or in a new session named
-- label if session is nil. Returns the assignment, or nil and a message, and
-- then a problem that did not stop the agent.
function M.launch(row, agent, session, label)
  local number = row.issue and row.issue.number
  local dir, branch = checkout(row.repo, branch_name(number and "issue-" .. number or "task", row.title))
  if not dir then return nil, branch end

  local prompt
  if number then
    prompt = fill(cfg.prompt, { repo = row.repo.name, number = tostring(number), title = row.title,
      url = row.url, body = row.body })
  else
    prompt = trim(("From %s, posted by %s:\n\n%s\n\n%s\n%s"):format(row.feed, row.id, row.title, row.body, row.url))
  end

  local argv
  if session then
    local tab = number and ("#%d %s"):format(number, agent.name) or agent.name
    argv = { "rex", "window", "new", "-s", session.session_id, tab, "-c", dir, "--focus=false", "--json", "--" }
  else
    argv = { "rex", "new", label, "-c", dir, "--window", label, "--json", "--" }
  end
  for _, a in ipairs(agent.command) do argv[#argv + 1] = fill(a, { prompt = prompt }) end
  local out, err = jobs.output(argv)
  if not out then return nil, err end
  local v = rex.json.decode(out) or {}
  local first = v.initial_windows and v.initial_windows[1] or v
  local a = {
    agent = agent.name, dir = dir, branch = branch, started = rex.time.format(rex.time.now()),
    session_id = v.session_id or session and session.session_id, label = session and session.label or label,
    window_id = first.window_id or "", block_id = first.block_ids and first.block_ids[1] or "",
  }
  local warn
  if cfg.label and number then
    local ok, problem = M.edit("edit", row.repo.name, number, "--add-label", fill(cfg.label, { agent = agent.name }))
    if not ok then warn = "label: " .. problem end
  end
  return a, warn
end

return M
