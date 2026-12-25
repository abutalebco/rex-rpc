-- rex-rpc/init.lua
-- Entry point loaded via `require("rex-rpc")` in Rex's init.lua.
-- Registers Command Palette actions (interactive setup, privacy toggles,
-- status, restart, uninstall) and auto-starts the background RPC daemon.

local util = require("rex-rpc.util")

local M = {}

local function is_daemon_healthy()
  local lock = util.read_json(util.lock_path())
  if not lock or lock.stop == true then
    return false
  end
  local hb = tonumber(lock.heartbeat) or 0
  return (os.time() - hb) < 9
end

function M.start_daemon(force_restart)
  util.ensure_dir(util.state_dir())
  if not force_restart and is_daemon_healthy() then
    return true, "already_running"
  end

  local rex_bin = util.find_rex_bin()
  local daemon_script = util.join(util.plugin_dir(), "daemon.lua")
  if not util.file_exists(daemon_script) then
    return false, "daemon.lua not found at " .. tostring(daemon_script)
  end

  local h, err = rex.exec.start(
    { rex_bin, "do", daemon_script, "--all" },
    { detach = true, stdout = false, stderr = false }
  )
  if not h then
    rex.log("warn", "rex-rpc: failed to start daemon: " .. tostring(err))
    return false, err
  end
  return true, "started"
end

function M.stop_daemon()
  util.ensure_dir(util.state_dir())
  util.write_json(util.lock_path(), {
    stop = true,
    heartbeat = 0,
  }, false)
end

local function prompt_for_app_id(current_masked)
  local hint = "Paste 17-20 digit ID from discord.com/developers/applications"
  if current_masked and current_masked ~= "Not set" then
    hint = "Current: " .. current_masked .. " — paste new Application ID"
  end

  for attempt = 1, 3 do
    local title = attempt == 1
      and "Discord Application ID"
      or "Invalid ID (must be 15-22 digits) — Try Again"
    local val, why = rex.ui.input({
      title = title,
      placeholder = hint,
      confirm = "Save Application ID",
    })
    if not val then
      return nil, why
    end
    local trimmed = val:match("^%s*(.-)%s*$")
    if util.is_valid_app_id(trimmed) then
      return trimmed
    end
  end
  return nil, "invalid_app_id"
end

local function run_first_time_wizard()
  local step1 = rex.ui.pick({
    title = "Discord RPC — First-Time Setup",
    items = {
      {
        id = "enter_id",
        title = "Enter Discord Application ID",
        subtitle = "I already have an Application ID from Discord Developer Portal",
      },
      {
        id = "open_portal",
        title = "Open Discord Developer Portal",
        subtitle = "Create a free app named 'Rex' and copy its Application ID",
      },
    },
  })

  if not step1 then
    return { status = "cancelled" }
  end

  if step1 == "open_portal" then
    pcall(rex.client.queue, "client.url.open", {
      url = "https://discord.com/developers/applications",
    })
    return {
      status = "opened_portal",
      message = "Opened Discord Developer Portal. Run 'Discord RPC: Setup & Configure' again once you copy your Application ID.",
    }
  end

  local app_id, why = prompt_for_app_id(nil)
  if not app_id then
    return { status = "cancelled", reason = why }
  end

  local folder_choice = rex.ui.pick({
    title = "Show current project folder name in Discord?",
    items = {
      {
        id = "on",
        title = "Show project folder name (Recommended)",
        subtitle = "Displays active tab's folder, e.g. 'rex-rpc · Tab 1 of 2'",
        detail = "ON",
      },
      {
        id = "off",
        title = "Hide project folder name (Privacy mode)",
        subtitle = "Only displays active agent/shell and tab position",
        detail = "OFF",
      },
    },
  })

  local show_folder = (folder_choice ~= "off")
  util.save_settings({
    client_id = app_id,
    show_folder = show_folder,
    enabled = true,
  })
  M.start_daemon(false)

  return {
    status = "configured",
    app_id_masked = util.mask_app_id(app_id),
    show_folder = show_folder,
    enabled = true,
  }
end

local function run_interactive_settings_menu()
  for _ = 1, 25 do
    local settings = util.load_settings()
    local st = util.read_json(util.status_path()) or {}
    local healthy = is_daemon_healthy()

    local status_line = st.status_text or (healthy and "Running" or "Starting...")
    if not healthy and settings.enabled ~= false then
      status_line = "Daemon stopped (select Restart Daemon)"
    end
    local presence_sub = "No active presence yet"
    if st.presence and st.presence.details then
      presence_sub = st.presence.details
      if st.presence.state and st.presence.state ~= "" then
        presence_sub = presence_sub .. " — " .. st.presence.state
      end
    end

    local choice = rex.ui.pick({
      title = "Discord RPC — Settings",
      items = {
        {
          id = "done",
          title = "Status: " .. status_line,
          subtitle = presence_sub,
          detail = "Close",
        },
        {
          id = "show_folder",
          title = "Show Project Folder Name",
          subtitle = "Display the active tab's working directory name in Discord",
          detail = (settings.show_folder ~= false) and "ON" or "OFF",
        },
        {
          id = "show_tab_count",
          title = "Show Tab Position",
          subtitle = "Display active tab count, e.g. 'Tab 2 of 4'",
          detail = (settings.show_tab_count ~= false) and "ON" or "OFF",
        },
        {
          id = "enabled",
          title = "Discord Rich Presence",
          subtitle = "Turn Discord Rich Presence on or off",
          detail = (settings.enabled ~= false) and "ON" or "OFF",
        },
        {
          id = "app_id",
          title = "Discord Application ID",
          subtitle = "Update your Discord Application ID (stored locally, never shared)",
          detail = util.mask_app_id(settings.client_id),
        },
        {
          id = "restart",
          title = "Reconnect / Restart Daemon",
          subtitle = "Restart the background Discord RPC process",
        },
        {
          id = "open_portal",
          title = "Open Discord Developer Portal",
          subtitle = "https://discord.com/developers/applications",
        },
      },
    })

    if not choice or choice == "done" then
      break
    elseif choice == "show_folder" then
      local next_val = not (settings.show_folder ~= false)
      util.save_settings({ show_folder = next_val })
      M.start_daemon(false)
    elseif choice == "show_tab_count" then
      local next_val = not (settings.show_tab_count ~= false)
      util.save_settings({ show_tab_count = next_val })
      M.start_daemon(false)
    elseif choice == "enabled" then
      local next_val = not (settings.enabled ~= false)
      util.save_settings({ enabled = next_val })
      if next_val then
        M.start_daemon(false)
      end
    elseif choice == "app_id" then
      local new_id = prompt_for_app_id(util.mask_app_id(settings.client_id))
      if new_id then
        util.save_settings({ client_id = new_id, enabled = true })
        M.start_daemon(false)
      end
    elseif choice == "restart" then
      M.start_daemon(true)
      break
    elseif choice == "open_portal" then
      pcall(rex.client.queue, "client.url.open", {
        url = "https://discord.com/developers/applications",
      })
      break
    end
  end

  local final_settings = util.load_settings()
  return {
    status = "ok",
    enabled = final_settings.enabled ~= false,
    show_folder = final_settings.show_folder ~= false,
    show_tab_count = final_settings.show_tab_count ~= false,
    app_id_masked = util.mask_app_id(final_settings.client_id),
  }
end

local function remove_require_from_init_lua()
  local init_path = os.getenv("REX_CONFIG")
  if not init_path or init_path == "" then
    init_path = util.join(util.rex_config_dir(), "init.lua")
  end
  local content = util.read_file(init_path)
  if not content then return end

  local lines = {}
  for line in (content .. "\n"):gmatch("(.-)\r?\n") do
    if not line:find("require%s*%(?%s*[\"']rex%-rpc[\"']%s*%)?")
      and not line:find("^%-%-%s*rex%-rpc")
    then
      lines[#lines + 1] = line
    end
  end
  -- Trim trailing blank lines
  while #lines > 0 and lines[#lines]:match("^%s*$") do
    table.remove(lines)
  end
  local out = table.concat(lines, "\n")
  if out ~= "" then out = out .. "\n" end
  util.write_file(init_path, out)
end

local function delete_plugin_dir()
  local dir = util.plugin_dir()
  if not dir or not dir:find("rex%-rpc") then return end
  if util.IS_WINDOWS then
    rex.exec({ "cmd.exe", "/c", "rmdir /s /q \"" .. dir .. "\"" }, { stdout = false, stderr = false })
  else
    rex.exec({ "/bin/rm", "-rf", dir }, { stdout = false, stderr = false })
  end
end

-- Register Rex Command Palette Actions

rex.action({
  name = "discord_rpc_setup",
  title = "Setup & Configure",
  category = "Discord RPC",
  description = "Interactive configuration for Discord Application ID, project folder privacy, and Rich Presence toggles.",
  keywords = "discord rpc rich presence setup configure app id privacy folder",
  run = function()
    local settings = util.load_settings()
    if not util.is_valid_app_id(settings.client_id) then
      return run_first_time_wizard()
    end
    return run_interactive_settings_menu()
  end,
})

rex.action({
  name = "discord_rpc_set_app_id",
  title = "Set Application ID",
  category = "Discord RPC",
  description = "Enter or change your Discord Application ID securely.",
  keywords = "discord rpc client application id key",
  run = function()
    local settings = util.load_settings()
    local new_id, why = prompt_for_app_id(util.mask_app_id(settings.client_id))
    if not new_id then
      return { status = "cancelled", reason = why }
    end
    util.save_settings({ client_id = new_id, enabled = true })
    M.start_daemon(false)
    return {
      status = "saved",
      app_id_masked = util.mask_app_id(new_id),
    }
  end,
})

rex.action({
  name = "discord_rpc_toggle_folder",
  title = "Toggle Folder Name (Privacy)",
  category = "Discord RPC",
  description = "Show or hide the current project folder name in your Discord Rich Presence.",
  keywords = "discord rpc privacy folder directory cwd toggle",
  run = function()
    local settings = util.load_settings()
    local next_val = not (settings.show_folder ~= false)
    util.save_settings({ show_folder = next_val })
    M.start_daemon(false)
    return {
      show_folder = next_val,
      message = next_val and "Project folder name: ON" or "Project folder name: OFF (Privacy mode)",
    }
  end,
})

rex.action({
  name = "discord_rpc_toggle",
  title = "Toggle On/Off",
  category = "Discord RPC",
  description = "Enable or disable Discord Rich Presence.",
  keywords = "discord rpc toggle enable disable pause",
  run = function()
    local settings = util.load_settings()
    local next_val = not (settings.enabled ~= false)
    util.save_settings({ enabled = next_val })
    if next_val then
      M.start_daemon(false)
    end
    return {
      enabled = next_val,
      message = next_val and "Discord Rich Presence enabled" or "Discord Rich Presence disabled",
    }
  end,
})

rex.action({
  name = "discord_rpc_status",
  title = "Status",
  category = "Discord RPC",
  description = "Inspect current Discord Rich Presence connection and detected tab state.",
  keywords = "discord rpc status debug connection",
  run = function()
    local settings = util.load_settings()
    local st = util.read_json(util.status_path()) or {}
    local healthy = is_daemon_healthy()

    local result = {
      daemon_running = healthy,
      enabled = settings.enabled ~= false,
      app_id_configured = util.is_valid_app_id(settings.client_id),
      app_id_masked = util.mask_app_id(settings.client_id),
      show_folder = settings.show_folder ~= false,
      show_tab_count = settings.show_tab_count ~= false,
      connected = healthy and (st.connected == true) or false,
      discord_user = st.discord_user,
      status_text = st.status_text or (healthy and "Running" or "Stopped"),
      last_error = st.last_error,
      presence = st.presence,
    }

    -- Show interactive summary if run from a UI client; silently skipped if run via CLI
    rex.ui.pick({
      title = "Discord RPC — Status",
      items = {
        {
          id = "conn",
          title = result.status_text,
          subtitle = result.last_error or "Daemon " .. (healthy and "healthy" or "not running"),
          detail = result.connected and "LIVE" or "IDLE",
        },
        {
          id = "pres",
          title = (st.presence and st.presence.details) or "No active presence",
          subtitle = (st.presence and st.presence.state) or "",
          detail = (st.presence and st.presence.kind) or "",
        },
        {
          id = "cfg",
          title = "App ID: " .. result.app_id_masked,
          subtitle = string.format(
            "Show Folder: %s · Show Tab Count: %s",
            result.show_folder and "ON" or "OFF",
            result.show_tab_count and "ON" or "OFF"
          ),
        },
      },
    })

    return result
  end,
})

rex.action({
  name = "discord_rpc_restart",
  title = "Restart Daemon",
  category = "Discord RPC",
  description = "Restart the background Discord Rich Presence daemon.",
  keywords = "discord rpc restart reconnect reload",
  run = function()
    local ok, info = M.start_daemon(true)
    return { ok = ok, status = info }
  end,
})

rex.action({
  name = "discord_rpc_uninstall",
  title = "Uninstall Plugin",
  category = "Discord RPC",
  description = "Stop Discord Rich Presence, remove require('rex-rpc') from init.lua, and delete plugin files.",
  keywords = "discord rpc remove uninstall delete",
  run = function(ctx)
    if ctx and ctx.origin ~= "cli" then
      local confirm = rex.ui.pick({
        title = "Uninstall Discord RPC from Rex?",
        items = {
          {
            id = "cancel",
            title = "Cancel",
            subtitle = "Keep rex-rpc installed",
          },
          {
            id = "confirm",
            title = "Uninstall rex-rpc",
            subtitle = "Stops daemon, cleans init.lua, and removes rex-rpc directory",
          },
        },
      })
      if confirm ~= "confirm" then
        return { status = "cancelled" }
      end
    end

    M.stop_daemon()
    remove_require_from_init_lua()
    delete_plugin_dir()
    pcall(rex.call, "server.config_reload")
    return { status = "uninstalled" }
  end,
})

-- Auto-start daemon on Rex config load
do
  local settings = util.load_settings()
  if settings.enabled ~= false then
    M.start_daemon(false)
  end
end

return M
