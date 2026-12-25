-- rex-rpc/config.lua
-- Default configuration for rex-rpc.
-- User preferences (Discord Application ID, privacy toggles, enabled state)
-- are stored separately in settings.json via the "Discord RPC: Setup & Configure"
-- command palette action so plugin updates never overwrite them.

return {
  -- Enable Discord Rich Presence
  enabled = true,

  -- Show the active tab's working directory folder name (e.g. "rex-rpc")
  show_folder = true,

  -- Show tab position (e.g. "Tab 2 of 4")
  show_tab_count = true,

  -- Behavior when all Rex desktop app windows are disconnected while server runs:
  -- "clear" = hide Discord presence when Rex app is closed
  -- "idle"  = show Idle presence
  when_app_closed = "clear",

  -- Base URL for Rich Presence PNG icons (public GitHub raw URLs)
  asset_base_url = "https://raw.githubusercontent.com/abutalebco/rex-rpc/main/assets",

  -- Optional user-defined agent rules checked before built-in agents:
  -- custom_agents = {
  --   { key = "myagent", label = "My Agent", icon = "terminal", bins = { "my-agent" } },
  -- },
  custom_agents = {},
}
