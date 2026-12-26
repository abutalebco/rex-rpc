-- rex-rpc/daemon.lua
-- Long-running Rex event listener (`rex do .../rex-rpc/daemon.lua --all`)
-- Watches Rex sessions, tab switches, window open/close, foreground processes,
-- and updates Discord Rich Presence in real time.

-- Ensure package.path resolves `require("rex-rpc.*")` regardless of cwd
do
  local info = debug and debug.getinfo and debug.getinfo(1, "S")
  local src = info and info.source or ""
  if src:sub(1, 1) == "@" then src = src:sub(2) end
  local sep = package.config:sub(1, 1)
  local plugin_dir = src:match("^(.*)[\\/][^\\/]+$")
  local parent_dir = plugin_dir and plugin_dir:match("^(.*)[\\/][^\\/]+$")
  if parent_dir and parent_dir ~= "" then
    package.path = parent_dir .. sep .. "?.lua;"
      .. parent_dir .. sep .. "?" .. sep .. "init.lua;"
      .. package.path
  end
end

local util = require("rex-rpc.util")
local detect = require("rex-rpc.detect")
local Discord = require("rex-rpc.discord")

math.randomseed(os.time() + math.floor((os.clock() or 0) * 100000))
local INSTANCE_ID = string.format("%d-%06d", os.time(), math.random(0, 999999))

local settings = util.load_settings()
local last_settings_seq = tonumber(settings.seq) or 0

local current_session_id = nil
local last_signature = nil
local last_payload_json = nil
local state_started_at = os.time()
local last_presence_summary = nil
local debounce_timer = nil

local function write_lock()
  util.write_json(util.lock_path(), {
    instance_id = INSTANCE_ID,
    heartbeat = os.time(),
    version = util.VERSION,
  }, false)
end

local function check_lock_ownership()
  local lock = util.read_json(util.lock_path())
  if not lock then
    return false, "lock removed"
  end
  if lock.stop == true then
    return false, "stop requested"
  end
  if lock.instance_id and lock.instance_id ~= INSTANCE_ID then
    return false, "superseded"
  end
  write_lock()
  return true
end

local rpc = nil

local function write_status(extra)
  local connected = rpc and rpc:is_connected() or false
  local app_id_set = util.is_valid_app_id(settings.client_id)
  local status_label = "Waiting"
  if settings.enabled == false then
    status_label = "Disabled"
  elseif not app_id_set then
    status_label = "Setup Required (Discord Application ID not set)"
  elseif connected then
    status_label = "Connected" .. (rpc.user and (" as @" .. rpc.user) or "")
  elseif rpc and rpc.connecting then
    status_label = "Connecting to Discord..."
  elseif rpc and rpc.last_error then
    status_label = "Disconnected: " .. rpc.last_error
  end

  local st = {
    instance_id = INSTANCE_ID,
    updated_at = os.time(),
    enabled = settings.enabled ~= false,
    app_id_configured = app_id_set,
    app_id_masked = util.mask_app_id(settings.client_id),
    show_folder = settings.show_folder ~= false,
    show_tab_count = settings.show_tab_count ~= false,
    connected = connected,
    discord_user = rpc and rpc.user or nil,
    last_error = rpc and rpc.last_error or nil,
    status_text = status_label,
    session_id = current_session_id,
    presence = last_presence_summary,
  }
  if extra then
    for k, v in pairs(extra) do st[k] = v end
  end
  util.write_json(util.status_path(), st, true)
end

rpc = Discord.new({
  client_id = settings.client_id,
  on_state_change = function()
    write_status()
  end,
})

local function inspect_clients_and_pid()
  local app_clients = {}
  local any_pid = 1000
  local ok, res = pcall(rex.call, "client.list")
  if ok and type(res) == "table" and type(res.clients) == "table" then
    for _, c in ipairs(res.clients) do
      if c.principal and type(c.principal.pid) == "number" and c.principal.pid > 0 then
        any_pid = c.principal.pid
      end
      if c.info and c.info.kind == "app" and c.connection_state == "connected" then
        app_clients[#app_clients + 1] = c
        if c.principal and type(c.principal.pid) == "number" and c.principal.pid > 0 then
          any_pid = c.principal.pid
        end
      end
    end
  end
  return app_clients, any_pid
end

local function find_active_session(app_clients)
  -- 1. If we already track a session that an app client is attached to, keep it
  if current_session_id then
    for _, c in ipairs(app_clients) do
      if type(c.session_ids) == "table" then
        for _, sid in ipairs(c.session_ids) do
          if sid == current_session_id then
            return current_session_id
          end
        end
      end
    end
  end

  -- 2. Otherwise pick the first session an app client is attached to
  for _, c in ipairs(app_clients) do
    if type(c.session_ids) == "table" and #c.session_ids > 0 then
      current_session_id = c.session_ids[1]
      return current_session_id
    end
  end

  -- 3. If an app client is open with 0 attached sessions (user closed all tabs/sessions!)
  if #app_clients > 0 then
    -- Check if current_session_id still exists
    if current_session_id then
      local ok_v, view = pcall(rex.call, "session.view", { session_id = current_session_id })
      if ok_v and type(view) == "table" then
        return current_session_id
      end
    end
    current_session_id = nil
    return nil
  end

  -- 4. No desktop app client connected: check when_app_closed preference
  if settings.when_app_closed == "clear" then
    return nil, "no_app_client"
  end

  local ok_s, sres = pcall(rex.call, "session.list")
  if ok_s and type(sres) == "table" and type(sres.sessions) == "table" and #sres.sessions > 0 then
    current_session_id = sres.sessions[1].session_id
    return current_session_id
  end
  current_session_id = nil
  return nil
end

local function find_focused_block_in_window(win)
  if not win then return nil end
  local target_id = win.focused_block_id
  local first_block = nil
  if type(win.layers) == "table" then
    for _, layer in ipairs(win.layers) do
      if type(layer.blocks) == "table" then
        for _, b in ipairs(layer.blocks) do
          if not first_block then first_block = b end
          if target_id and b.block_id == target_id then
            return b
          end
        end
      end
    end
  end
  return first_block
end

local function compute_presence()
  -- Preview override hook (allows testing or previewing states cleanly)
  if settings.preview_state and type(settings.preview_state) == "table" then
    local p = settings.preview_state
    if not p.expires_at or p.expires_at > os.time() then
      return p, 1000
    end
  end

  local app_clients, pid = inspect_clients_and_pid()
  local sid, reason = find_active_session(app_clients)

  if reason == "no_app_client" then
    return nil, pid, "no_app_client"
  end

  -- No session attached -> Idle ("No open tabs")
  if not sid then
    return detect.build_idle_presence(settings), pid
  end

  local ok_v, view = pcall(rex.call, "session.view", { session_id = sid })
  if not ok_v or type(view) ~= "table" then
    current_session_id = nil
    return detect.build_idle_presence(settings), pid
  end

  local windows = view.windows or {}
  if #windows == 0 then
    return detect.build_idle_presence(settings), pid
  end

  local active_win = nil
  local active_idx = 1
  for i, w in ipairs(windows) do
    if view.active_window_id and w.window_id == view.active_window_id then
      active_win = w
      active_idx = i
      break
    end
  end
  if not active_win then
    active_win = windows[1]
    active_idx = 1
  end

  local block = find_focused_block_in_window(active_win)
  local tab_ctx = {
    session_id = sid,
    session_label = view.label,
    window_id = active_win.window_id,
    window_label = active_win.label,
    tab_index = active_idx,
    tab_total = #windows,
  }

  return detect.detect_block(block, tab_ctx, settings), pid
end

local function build_discord_activity(p, start_ts)
  local assets = {}
  if p.large_image then
    assets.large_image = p.large_image
    assets.large_text = p.large_text or "Rex Terminal"
  end
  if p.small_image then
    assets.small_image = p.small_image
    assets.small_text = p.small_text or "Rex Terminal"
  end

  local activity = {
    details = p.details,
    timestamps = {
      start = start_ts,
    },
    assets = next(assets) and assets or nil,
  }
  if p.state and p.state ~= "" then
    activity.state = p.state
  end
  return activity
end

local function refresh(force)
  if settings.enabled == false then
    last_presence_summary = { kind = "disabled", details = "Disabled" }
    last_payload_json = nil
    rpc:clear_activity(1000)
    rpc:close()
    write_status()
    return
  end

  if not util.is_valid_app_id(settings.client_id) then
    last_presence_summary = { kind = "unconfigured", details = "Setup Required" }
    last_payload_json = nil
    rpc:close()
    write_status()
    return
  end

  local presence, pid, reason = compute_presence()
  if not presence then
    last_presence_summary = { kind = "hidden", details = reason or "Rex app closed" }
    if last_payload_json ~= "CLEAR" or force then
      last_payload_json = "CLEAR"
      rpc:clear_activity(pid)
      rpc:close()
    end
    write_status()
    return
  end

  if presence.signature ~= last_signature then
    last_signature = presence.signature
    state_started_at = os.time()
  end

  local activity = build_discord_activity(presence, state_started_at)
  local encoded = rex.json.encode(activity)

  last_presence_summary = {
    kind = presence.kind,
    agent_key = presence.agent_key,
    label = presence.label,
    details = presence.details,
    state = presence.state,
    large_image = presence.large_image,
    small_image = presence.small_image,
    in_wsl = presence.in_wsl or false,
    wsl_distro = presence.wsl_distro,
    started_at = state_started_at,
  }

  if force or encoded ~= last_payload_json or not rpc:is_connected() then
    last_payload_json = encoded
    rpc:set_activity(pid, activity)
  end

  write_status()
end

local function schedule_refresh(delay)
  if debounce_timer and debounce_timer:active() then
    return
  end
  debounce_timer = rex.after(delay or 0.10, function()
    debounce_timer = nil
    refresh(false)
  end)
end

local function reload_settings_if_changed()
  local fresh = util.load_settings()
  local seq = tonumber(fresh.seq) or 0
  if seq ~= last_settings_seq
    or fresh.client_id ~= settings.client_id
    or fresh.enabled ~= settings.enabled
    or fresh.show_folder ~= settings.show_folder
    or fresh.show_tab_count ~= settings.show_tab_count
  then
    settings = fresh
    last_settings_seq = seq
    rpc:set_client_id(settings.client_id)
    last_payload_json = nil
    refresh(true)
  end
end

-- Claim lock ownership on startup
util.ensure_dir(util.state_dir())
write_lock()
refresh(true)

-- Subscribe to Rex server, session, and terminal events
local SESSION_SWITCH_EVENTS = {
  "active_window_changed",
  "window_created",
  "window_closed",
  "window_label_changed",
  "session_view_changed",
  "block_created",
  "block_closed",
  "block_owner_changed",
}

for _, ev_name in ipairs(SESSION_SWITCH_EVENTS) do
  rex.on(ev_name, function(ctx, ev)
    local sid = (ev and ev.session_id) or (ctx and ctx.session_id)
    if sid then
      local app_clients = inspect_clients_and_pid()
      local attached = (#app_clients == 0)
      for _, c in ipairs(app_clients) do
        if type(c.session_ids) == "table" then
          for _, csid in ipairs(c.session_ids) do
            if csid == sid then
              attached = true
              break
            end
          end
        end
      end
      if attached then
        current_session_id = sid
      end
    end
    schedule_refresh(0.08)
  end)
end

local TERMINAL_EVENTS = {
  "terminal.process_changed",
  "terminal.title_changed",
  "terminal.pwd_changed",
  "terminal.program_status_changed",
  "terminal.program_resume_changed",
  "terminal.child_exited",
}

for _, ev_name in ipairs(TERMINAL_EVENTS) do
  rex.on(ev_name, function(ctx, ev)
    local sid = (ev and ev.session_id) or (ctx and ctx.session_id)
    if not current_session_id or sid == current_session_id then
      schedule_refresh(0.10)
    end
  end)
end

local SERVER_EVENTS = {
  "session_created",
  "session_destroyed",
  "client_joined",
  "client_left",
  "client_changed",
  "client_connected",
  "client_disconnected",
}

for _, ev_name in ipairs(SERVER_EVENTS) do
  rex.on(ev_name, function(_, ev)
    if ev_name == "session_destroyed" and ev and ev.session_id == current_session_id then
      current_session_id = nil
    end
    schedule_refresh(0.10)
  end)
end

-- Periodic heartbeat, settings hot-reload, Discord reconnect, and process poll
rex.every(2, function()
  local alive = check_lock_ownership()
  if not alive then
    rpc:clear_activity(1000)
    rpc:close()
    rex.stop(0)
    return
  end
  reload_settings_if_changed()
  refresh(false)
end)
