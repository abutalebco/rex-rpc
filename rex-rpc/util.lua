-- rex-rpc/util.lua
-- Cross-platform helpers for paths, JSON files, process discovery, and settings.

local M = {}

M.VERSION = "0.1.0"
M.SEP = package.config:sub(1, 1)
M.IS_WINDOWS = (M.SEP == "\\")

function M.join(...)
  local parts = { ... }
  local out = {}
  for i = 1, #parts do
    local p = parts[i]
    if p and p ~= "" then
      if #out > 0 then
        p = p:gsub("^[\\/]+", "")
      end
      if i < #parts then
        p = p:gsub("[\\/]+$", "")
      end
      out[#out + 1] = p
    end
  end
  return table.concat(out, M.SEP)
end

function M.dirname(path)
  if not path then return nil end
  local clean = path:gsub("[\\/]+$", "")
  local dir = clean:match("^(.*)[\\/][^\\/]+$")
  return dir
end

function M.basename(path)
  if not path or path == "" then return nil end
  -- Strip file://hostname prefix if OSC 7 URL
  if path:sub(1, 7) == "file://" then
    local rest = path:sub(8)
    local slash = rest:find("/")
    if slash then
      path = rest:sub(slash)
      -- On Windows OSC 7 can be /C:/Users/...
      if M.IS_WINDOWS and path:match("^/%a:/") then
        path = path:sub(2)
      end
    end
    -- URL-decode percent-encoded characters (e.g. %20)
    path = path:gsub("%%(%x%x)", function(h)
      return string.char(tonumber(h, 16))
    end)
  end
  local clean = path:gsub("[\\/]+$", "")
  if clean == "" then return "/" end
  -- Drive root like C:
  if M.IS_WINDOWS and clean:match("^%a:$") then
    return clean .. "\\"
  end
  return clean:match("([^\\/]+)$") or clean
end

function M.normalize_path(path)
  if not path then return nil end
  if path:sub(1, 7) == "file://" then
    local rest = path:sub(8)
    local slash = rest:find("/")
    if slash then
      path = rest:sub(slash)
      if M.IS_WINDOWS and path:match("^/%a:/") then
        path = path:sub(2)
      end
    end
    path = path:gsub("%%(%x%x)", function(h)
      return string.char(tonumber(h, 16))
    end)
  end
  if M.IS_WINDOWS then
    path = path:gsub("/", "\\")
  end
  return path:gsub("[\\/]+$", "")
end

function M.home_dir()
  if rex and rex.fs and rex.fs.home_dir then
    local ok, h = pcall(rex.fs.home_dir)
    if ok and h and h ~= "" then return h end
  end
  return os.getenv("USERPROFILE") or os.getenv("HOME") or ""
end

function M.is_home_dir(path)
  if not path or path == "" then return false end
  local norm = M.normalize_path(path)
  local home = M.normalize_path(M.home_dir())
  if not norm or not home or home == "" then return false end
  if M.IS_WINDOWS then
    return norm:lower() == home:lower()
  end
  return norm == home
end

function M.rex_config_dir()
  local explicit = os.getenv("REX_CONFIG")
  if explicit and explicit ~= "" then
    return M.dirname(explicit)
  end
  if M.IS_WINDOWS then
    local appdata = os.getenv("APPDATA")
    if appdata and appdata ~= "" then
      return M.join(appdata, "rex")
    end
    return M.join(M.home_dir(), "AppData", "Roaming", "rex")
  else
    local xdg = os.getenv("XDG_CONFIG_HOME")
    if xdg and xdg ~= "" then
      return M.join(xdg, "rex")
    end
    return M.join(M.home_dir(), ".config", "rex")
  end
end

function M.plugin_dir()
  if debug and debug.getinfo then
    local info = debug.getinfo(1, "S")
    if info and info.source then
      local src = info.source
      if src:sub(1, 1) == "@" then src = src:sub(2) end
      local dir = M.dirname(src)
      if dir and dir ~= "" and dir ~= "." then
        return dir
      end
    end
  end
  return M.join(M.rex_config_dir(), "rex-rpc")
end

function M.ensure_dir(dir)
  if not dir or dir == "" then return false end
  if M.file_exists(dir) then return true end
  if rex and rex.fs and rex.fs.mkdir then
    local ok = pcall(rex.fs.mkdir, dir)
    if ok and M.file_exists(dir) then return true end
  end
  if M.IS_WINDOWS then
    rex.exec({ "cmd.exe", "/c", "if not exist \"" .. dir .. "\" mkdir \"" .. dir .. "\"" }, { stdout = false, stderr = false })
  else
    rex.exec({ "/bin/mkdir", "-p", dir }, { stdout = false, stderr = false })
  end
  return true
end

function M.file_exists(path)
  if not path then return false end
  if rex and rex.fs and rex.fs.exists then
    local ok, ex = pcall(rex.fs.exists, path)
    if ok then return ex == true end
  end
  local f = io.open(path, "rb")
  if f then
    f:close()
    return true
  end
  return false
end

function M.read_file(path)
  if not path then return nil end
  local f, err = io.open(path, "rb")
  if not f then return nil, err end
  local data = f:read("*a")
  f:close()
  return data
end

function M.write_file(path, content)
  local dir = M.dirname(path)
  if dir then M.ensure_dir(dir) end
  local tmp = path .. ".tmp"
  local f, err = io.open(tmp, "wb")
  if not f then
    -- Fallback direct write
    local fd, derr = io.open(path, "wb")
    if not fd then return nil, derr or err end
    fd:write(content)
    fd:close()
    return true
  end
  f:write(content)
  f:close()
  if M.IS_WINDOWS then
    os.remove(path)
  end
  local ok, rerr = os.rename(tmp, path)
  if not ok then
    os.remove(tmp)
    local fd, derr = io.open(path, "wb")
    if not fd then return nil, derr or rerr end
    fd:write(content)
    fd:close()
  end
  return true
end

function M.read_json(path)
  local raw, err = M.read_file(path)
  if not raw or raw == "" then return nil, err end
  local ok, data = pcall(rex.json.decode, raw)
  if not ok or type(data) ~= "table" then
    return nil, "invalid json"
  end
  return data
end

function M.write_json(path, tbl, indent)
  local ok, encoded = pcall(rex.json.encode, tbl, { indent = indent ~= false })
  if not ok or not encoded then
    return nil, "encode failed"
  end
  return M.write_file(path, encoded .. "\n")
end

function M.settings_path()
  return M.join(M.plugin_dir(), "settings.json")
end

function M.state_dir()
  return M.join(M.plugin_dir(), "state")
end

function M.lock_path()
  return M.join(M.state_dir(), "lock.json")
end

function M.status_path()
  return M.join(M.state_dir(), "status.json")
end

function M.load_defaults()
  local ok, cfg = pcall(require, "rex-rpc.config")
  if ok and type(cfg) == "table" then
    return cfg
  end
  return {
    enabled = true,
    show_folder = true,
    show_tab_count = true,
    when_app_closed = "idle",
    asset_base_url = "https://raw.githubusercontent.com/abutalebco/rex-rpc/main/assets",
  }
end

function M.load_settings()
  local defaults = M.load_defaults()
  local saved = M.read_json(M.settings_path()) or {}
  local merged = {}
  for k, v in pairs(defaults) do merged[k] = v end
  for k, v in pairs(saved) do merged[k] = v end
  return merged, saved
end

function M.save_settings(updates)
  local _, saved = M.load_settings()
  for k, v in pairs(updates) do
    if v == rex.json.null then
      saved[k] = nil
    else
      saved[k] = v
    end
  end
  saved.updated_at = os.time()
  saved.seq = (tonumber(saved.seq) or 0) + 1
  return M.write_json(M.settings_path(), saved, true)
end

function M.mask_app_id(app_id)
  if not app_id or app_id == "" then
    return "Not set"
  end
  local s = tostring(app_id):match("^%s*(.-)%s*$")
  if #s <= 4 then return "****" end
  return "********" .. s:sub(-4)
end

function M.is_valid_app_id(app_id)
  if type(app_id) ~= "string" then return false end
  local trimmed = app_id:match("^%s*(.-)%s*$")
  return trimmed:match("^%d+$") ~= nil and #trimmed >= 15 and #trimmed <= 22
end

function M.find_rex_bin()
  if M.IS_WINDOWS then
    local localapp = os.getenv("LOCALAPPDATA")
    if localapp and localapp ~= "" then
      local p = M.join(localapp, "Superlogical", "Rex", "bin", "rex.exe")
      if M.file_exists(p) then return p end
    end
    return "rex"
  else
    local candidates = {
      "/opt/homebrew/bin/rex",
      "/usr/local/bin/rex",
      M.join(M.home_dir(), ".local", "bin", "rex"),
      "/Applications/Rex.app/Contents/Resources/bin/rex",
      "/Applications/Rex.app/Contents/MacOS/rex",
    }
    for _, c in ipairs(candidates) do
      if M.file_exists(c) then return c end
    end
    return "rex"
  end
end

return M
