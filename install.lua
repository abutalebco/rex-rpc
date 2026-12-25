-- install.lua
-- One-command installer for rex-rpc (macOS & Windows).
--
-- Remote install:
--   macOS:   curl -fsSL https://raw.githubusercontent.com/abutalebco/rex-rpc/main/install.lua | rex do -
--   Windows: curl.exe -fsSL https://raw.githubusercontent.com/abutalebco/rex-rpc/main/install.lua | rex do -
--
-- Local install (from a cloned repo):
--   rex do ./install.lua

local REPO_RAW_BASE = "https://raw.githubusercontent.com/abutalebco/rex-rpc/main"
local FILES = {
  "init.lua",
  "util.lua",
  "config.lua",
  "detect.lua",
  "discord.lua",
  "daemon.lua",
}

local SEP = package.config:sub(1, 1)
local IS_WINDOWS = (SEP == "\\")

local function join(...)
  local parts = { ... }
  local out = {}
  for i = 1, #parts do
    local p = parts[i]
    if p and p ~= "" then
      if #out > 0 then p = p:gsub("^[\\/]+", "") end
      if i < #parts then p = p:gsub("[\\/]+$", "") end
      out[#out + 1] = p
    end
  end
  return table.concat(out, SEP)
end

local function dirname(path)
  if not path then return nil end
  local clean = path:gsub("[\\/]+$", "")
  return clean:match("^(.*)[\\/][^\\/]+$")
end

local function file_exists(path)
  local f = io.open(path, "rb")
  if f then f:close() return true end
  return false
end

local function read_file(path)
  local f, err = io.open(path, "rb")
  if not f then return nil, err end
  local d = f:read("*a")
  f:close()
  return d
end

local function write_file(path, data)
  local f, err = io.open(path, "wb")
  if not f then error("Failed to write " .. path .. ": " .. tostring(err)) end
  f:write(data)
  f:close()
end

local function ensure_dir(dir)
  if file_exists(dir) then return end
  if rex.fs and rex.fs.mkdir then
    local ok = pcall(rex.fs.mkdir, dir)
    if ok and file_exists(dir) then return end
  end
  if IS_WINDOWS then
    rex.exec({ "cmd.exe", "/c", "if not exist \"" .. dir .. "\" mkdir \"" .. dir .. "\"" })
  else
    rex.exec({ "/bin/mkdir", "-p", dir })
  end
end

local function home_dir()
  if rex.fs and rex.fs.home_dir then
    local ok, h = pcall(rex.fs.home_dir)
    if ok and h and h ~= "" then return h end
  end
  return os.getenv("USERPROFILE") or os.getenv("HOME") or ""
end

local function resolve_init_lua_path()
  local explicit = os.getenv("REX_CONFIG")
  if explicit and explicit ~= "" then
    return explicit
  end
  if IS_WINDOWS then
    local appdata = os.getenv("APPDATA")
    local base = (appdata and appdata ~= "")
      and join(appdata, "rex")
      or join(home_dir(), "AppData", "Roaming", "rex")
    return join(base, "init.lua")
  else
    local xdg = os.getenv("XDG_CONFIG_HOME")
    local base = (xdg and xdg ~= "")
      and join(xdg, "rex")
      or join(home_dir(), ".config", "rex")
    return join(base, "init.lua")
  end
end

local function fetch_url(url)
  local curl_bin = IS_WINDOWS and "curl.exe" or "curl"
  local r, err = rex.exec({ curl_bin, "-fsSL", url }, { timeout = 20 })
  if r and r.ok and r.stdout and r.stdout ~= "" then
    return r.stdout
  end
  if IS_WINDOWS then
    local ps = "Invoke-RestMethod -UseBasicParsing -Uri '" .. url .. "'"
    local rp = rex.exec({ "powershell.exe", "-NoProfile", "-NonInteractive", "-Command", ps }, { timeout = 20 })
    if rp and rp.ok and rp.stdout and rp.stdout ~= "" then
      return rp.stdout
    end
  end
  error("Failed to download " .. url .. ": " .. tostring((r and r.stderr) or err))
end

local function detect_local_source_dir()
  if rex.args and rex.args.remote then
    return nil
  end
  -- Check relative to install.lua script if invoked as `rex do ./install.lua`
  if debug and debug.getinfo then
    local info = debug.getinfo(1, "S")
    local src = info and info.source or ""
    if src:sub(1, 1) == "@" then src = src:sub(2) end
    local dir = dirname(src)
    if dir and dir ~= "" then
      local candidate = join(dir, "rex-rpc")
      if file_exists(join(candidate, "init.lua")) and file_exists(join(candidate, "daemon.lua")) then
        return candidate
      end
    end
  end
  local cwd_candidate = join(".", "rex-rpc")
  if file_exists(join(cwd_candidate, "init.lua")) and file_exists(join(cwd_candidate, "daemon.lua")) then
    return cwd_candidate
  end
  return nil
end

local init_lua = resolve_init_lua_path()
local config_dir = dirname(init_lua)
local target_dir = join(config_dir, "rex-rpc")

print("Installing rex-rpc into " .. target_dir .. " ...")
ensure_dir(config_dir)
ensure_dir(target_dir)
ensure_dir(join(target_dir, "state"))

-- Stop any old daemon cleanly before replacing files so it respawns fresh on reload
local lock_file = join(target_dir, "state", "lock.json")
if file_exists(lock_file) then
  pcall(write_file, lock_file, '{"stop":true,"heartbeat":0}\n')
  if rex.sleep then rex.sleep(0.3) end
end

local local_src = detect_local_source_dir()
for _, name in ipairs(FILES) do
  local content = nil
  if local_src then
    content = assert(read_file(join(local_src, name)), "Missing local file: " .. name)
  else
    local url = REPO_RAW_BASE .. "/rex-rpc/" .. name
    content = fetch_url(url)
  end
  write_file(join(target_dir, name), content)
  print("  + rex-rpc/" .. name)
end

-- Ensure require("rex-rpc") is in init.lua
local existing = read_file(init_lua) or ""
if not existing:find("require%s*%(?%s*[\"']rex%-rpc[\"']%s*%)?") then
  local sep_nl = (existing ~= "" and not existing:find("\n$")) and "\n" or ""
  local updated = existing .. sep_nl .. "\n-- Discord Rich Presence (rex-rpc)\nrequire(\"rex-rpc\")\n"
  write_file(init_lua, updated)
  print("  + Added require(\"rex-rpc\") to " .. init_lua)
else
  print("  = init.lua already loads rex-rpc")
end

-- Optional CLI bootstrap args: `rex do install.lua show_folder=false`
local settings_path = join(target_dir, "settings.json")
if rex.args and (rex.args.show_folder ~= nil or rex.args.enabled ~= nil) then
  local cur = {}
  if file_exists(settings_path) then
    local ok, dec = pcall(rex.json.decode, read_file(settings_path) or "{}")
    if ok and type(dec) == "table" then cur = dec end
  end
  if rex.args.show_folder ~= nil then
    cur.show_folder = (rex.args.show_folder ~= false and rex.args.show_folder ~= "false")
  end
  if rex.args.enabled ~= nil then
    cur.enabled = (rex.args.enabled ~= false and rex.args.enabled ~= "false")
  end
  cur.seq = (tonumber(cur.seq) or 0) + 1
  write_file(settings_path, rex.json.encode(cur, { indent = true }) .. "\n")
end

-- Reload Rex server configuration so actions and daemon activate immediately
local ok_reload, reload_res = pcall(rex.call, "server.config_reload")
if ok_reload and reload_res then
  print("  + Reloaded Rex configuration")
else
  rex.exec({ "rex", "config", "reload" })
end

local shortcut = IS_WINDOWS and "Ctrl+Shift+P" or "Cmd+Shift+P"
print("")
print("rex-rpc installed successfully!")
if not file_exists(settings_path) then
  print("Next step:")
  print("  1. Open the Rex Command Palette (" .. shortcut .. ")")
  print("  2. Run: Discord RPC: Setup & Configure")
  print("  3. Enter your Discord Application ID and choose your folder privacy preference.")
end

return {
  installed = true,
  plugin_dir = target_dir,
  init_lua = init_lua,
  source = local_src and "local" or "github",
}
