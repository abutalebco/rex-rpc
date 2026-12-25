-- rex-rpc/discord.lua
-- Non-blocking pure-Lua Discord IPC client for Windows and macOS.
-- Framing: <uint32_le opcode><uint32_le length><JSON payload>
-- Opcodes: 0 = HANDSHAKE, 1 = FRAME, 2 = CLOSE, 3 = PING, 4 = PONG

local util = require("rex-rpc.util")

local M = {}
M.__index = M

local OP_HANDSHAKE = 0
local OP_FRAME = 1
local OP_CLOSE = 2
local OP_PING = 3
local OP_PONG = 4

local WINDOWS_BRIDGE_PS = [[
$ErrorActionPreference = 'Stop'
$connected = $false
$pipe = $null
for ($i = 0; $i -le 9; $i++) {
  try {
    $p = [System.IO.Pipes.NamedPipeClientStream]::new('.', "discord-ipc-$i", [System.IO.Pipes.PipeDirection]::InOut, [System.IO.Pipes.PipeOptions]::Asynchronous)
    $p.Connect(400)
    $pipe = $p
    $connected = $true
    break
  } catch {
    if ($p) { try { $p.Dispose() } catch {} }
  }
}
if (-not $connected) {
  [Console]::Error.WriteLine("NO_DISCORD_PIPE")
  exit 2
}
$stdin = [Console]::OpenStandardInput()
$stdout = [Console]::OpenStandardOutput()
$tIn = $stdin.CopyToAsync($pipe)
$tOut = $pipe.CopyToAsync($stdout)
[System.Threading.Tasks.Task]::WaitAny(@($tIn, $tOut)) | Out-Null
try { $pipe.Dispose() } catch {}
]]

local UNIX_PYTHON_BRIDGE = [[
import os, socket, select, sys
path = sys.argv[1]
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.settimeout(2.0)
s.connect(path)
s.setblocking(False)
fd_in = sys.stdin.fileno()
fd_out = sys.stdout.fileno()
while True:
    r, _, _ = select.select([fd_in, s], [], [])
    if fd_in in r:
        data = os.read(fd_in, 16384)
        if not data:
            break
        s.sendall(data)
    if s in r:
        data = s.recv(16384)
        if not data:
            break
        os.write(fd_out, data)
s.close()
]]

local function pack_frame(op, tbl_or_raw)
  local payload = tbl_or_raw
  if type(tbl_or_raw) == "table" then
    payload = rex.json.encode(tbl_or_raw)
  end
  payload = payload or "{}"
  return string.pack("<I4I4", op, #payload) .. payload
end

local function find_unix_discord_socket()
  local dirs = {}
  local seen = {}
  local function add_dir(d)
    if d and d ~= "" then
      d = d:gsub("/+$", "")
      if not seen[d] then
        seen[d] = true
        dirs[#dirs + 1] = d
      end
    end
  end

  add_dir(os.getenv("XDG_RUNTIME_DIR"))
  add_dir(os.getenv("TMPDIR"))
  add_dir(os.getenv("TMP"))
  add_dir(os.getenv("TEMP"))
  add_dir("/tmp")

  -- On macOS, launchd services sometimes lack $TMPDIR; check /var/folders via getconf if needed
  if #dirs <= 1 then
    local r = rex.exec({ "/usr/bin/getconf", "DARWIN_USER_TEMP_DIR" }, { timeout = 2 })
    if r and r.ok and r.stdout then
      add_dir(r.stdout:match("^%s*(.-)%s*$"))
    end
  end

  local subdirs = { "", "/app/com.discordapp.Discord", "/snap.discord" }
  for _, base in ipairs(dirs) do
    for _, sub in ipairs(subdirs) do
      for i = 0, 9 do
        local candidate = base .. sub .. "/discord-ipc-" .. tostring(i)
        if rex.fs and rex.fs.stat then
          local ok, st = pcall(rex.fs.stat, candidate)
          if ok and st then
            return candidate
          end
        elseif util.file_exists(candidate) then
          return candidate
        end
      end
    end
  end
  return nil
end

function M.new(opts)
  local self = setmetatable({}, M)
  self.client_id = opts and opts.client_id or nil
  self.on_state_change = opts and opts.on_state_change or nil
  self.handle = nil
  self.ready = false
  self.connecting = false
  self.rx_buf = ""
  self.nonce_seq = 0
  self.user = nil
  self.last_error = nil
  self.pending = nil
  self.last_connect_attempt = 0
  return self
end

function M:notify()
  if self.on_state_change then
    pcall(self.on_state_change, self)
  end
end

function M:is_connected()
  return self.ready and self.handle ~= nil and self.handle:running()
end

function M:set_client_id(new_id)
  local clean = type(new_id) == "string" and new_id:match("^%s*(.-)%s*$") or nil
  if clean == "" then clean = nil end
  if clean == self.client_id then return end
  self:close()
  self.client_id = clean
  self.last_error = nil
end

function M:_send_raw(op, payload)
  if not self.handle or not self.handle:running() then
    return false, "not running"
  end
  local frame = pack_frame(op, payload)
  local ok, err = self.handle:write(frame)
  if not ok then
    self.last_error = "IPC write failed: " .. tostring(err)
    self:close(true)
    return false, err
  end
  return true
end

function M:_flush_pending()
  if not self.ready or not self.pending then return end
  local item = self.pending
  self.pending = nil
  self:_send_activity_now(item.pid, item.activity)
end

function M:_handle_frame(op, body)
  if op == OP_PING then
    self:_send_raw(OP_PONG, body)
    return
  end

  local ok, msg = pcall(rex.json.decode, body)
  if not ok or type(msg) ~= "table" then
    return
  end

  if op == OP_CLOSE then
    local code = msg.code and tostring(msg.code) or "?"
    local text = msg.message or "Connection closed by Discord"
    self.last_error = string.format("%s (code %s)", text, code)
    self.ready = false
    self.connecting = false
    self:close(true)
    self:notify()
    return
  end

  if op == OP_FRAME then
    if msg.cmd == "DISPATCH" and msg.evt == "READY" then
      self.ready = true
      self.connecting = false
      self.last_error = nil
      if msg.data and msg.data.user then
        self.user = msg.data.user.username
      end
      self:_flush_pending()
      self:notify()
    elseif msg.evt == "ERROR" then
      local emsg = (msg.data and msg.data.message) or "Discord RPC error"
      self.last_error = emsg
      self:notify()
    end
  end
end

function M:_on_stdout(chunk)
  if not chunk or chunk == "" then return end
  self.rx_buf = self.rx_buf .. chunk
  while #self.rx_buf >= 8 do
    local op, len = string.unpack("<I4I4", self.rx_buf, 1)
    if len > 1048576 then
      -- Corrupted stream guard
      self.last_error = "Invalid IPC frame length"
      self:close(true)
      return
    end
    if #self.rx_buf < 8 + len then
      break
    end
    local body = self.rx_buf:sub(9, 8 + len)
    self.rx_buf = self.rx_buf:sub(9 + len)
    self:_handle_frame(op, body)
  end
end

function M:connect()
  if not self.client_id or not util.is_valid_app_id(self.client_id) then
    self.last_error = "Discord Application ID not configured"
    return false, self.last_error
  end

  if self.handle and self.handle:running() then
    return true
  end

  local now = os.time()
  if now - self.last_connect_attempt < 3 then
    return false, "throttled"
  end
  self.last_connect_attempt = now

  self:close(true)
  self.rx_buf = ""
  self.ready = false
  self.connecting = true

  local argv = nil
  if util.IS_WINDOWS then
    argv = {
      "powershell.exe",
      "-NoProfile",
      "-NonInteractive",
      "-ExecutionPolicy",
      "Bypass",
      "-Command",
      WINDOWS_BRIDGE_PS,
    }
  else
    local sock = find_unix_discord_socket()
    if not sock then
      self.connecting = false
      self.last_error = "Discord IPC socket not found (is Discord running?)"
      return false, self.last_error
    end
    if util.file_exists("/usr/bin/nc") then
      argv = { "/usr/bin/nc", "-U", sock }
    elseif util.file_exists("/usr/bin/python3") then
      argv = { "/usr/bin/python3", "-c", UNIX_PYTHON_BRIDGE, sock }
    else
      argv = { "nc", "-U", sock }
    end
  end

  local stderr_buf = ""
  local h, err = rex.exec.start(argv, {
    stdin = true,
    text = false,
    stdout = function(chunk)
      self:_on_stdout(chunk)
    end,
    stderr = function(chunk)
      if chunk then
        stderr_buf = (stderr_buf .. chunk):sub(-512)
        if stderr_buf:find("NO_DISCORD_PIPE") then
          self.last_error = "Discord is not running"
          self.connecting = false
          self.ready = false
        end
      end
    end,
  })

  if not h then
    self.connecting = false
    self.last_error = "Failed to start IPC bridge: " .. tostring(err)
    return false, self.last_error
  end

  self.handle = h
  local ok, werr = self:_send_raw(OP_HANDSHAKE, {
    v = 1,
    client_id = tostring(self.client_id),
  })
  if not ok then
    self.connecting = false
    return false, werr
  end
  return true
end

function M:_next_nonce()
  self.nonce_seq = self.nonce_seq + 1
  return string.format("rex-rpc-%d-%d", os.time(), self.nonce_seq)
end

function M:_send_activity_now(pid, activity)
  local payload = {
    cmd = "SET_ACTIVITY",
    args = {
      pid = pid or 1000,
      activity = activity ~= nil and activity or rex.json.null,
    },
    nonce = self:_next_nonce(),
  }
  return self:_send_raw(OP_FRAME, payload)
end

function M:set_activity(pid, activity)
  if not self.client_id or not util.is_valid_app_id(self.client_id) then
    self.last_error = "Discord Application ID not configured"
    return false, self.last_error
  end

  if self:is_connected() then
    return self:_send_activity_now(pid, activity)
  end

  self.pending = { pid = pid, activity = activity }
  if not (self.handle and self.handle:running() and self.connecting) then
    return self:connect()
  end
  return true
end

function M:clear_activity(pid)
  self.pending = nil
  if self:is_connected() then
    pcall(function()
      self:_send_activity_now(pid, nil)
    end)
  end
end

function M:close(keep_error)
  self.ready = false
  self.connecting = false
  self.rx_buf = ""
  if not keep_error then
    self.last_error = nil
  end
  if self.handle then
    local h = self.handle
    self.handle = nil
    pcall(function() h:close_stdin() end)
    pcall(function()
      if h:running() then h:kill() end
    end)
  end
end

return M
