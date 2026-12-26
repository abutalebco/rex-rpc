-- rex-rpc/detect.lua
-- Detects the current Rex session/tab state: AI coding agents, WSL, shells,
-- built-in Rex blocks, or Idle when all tabs in the session are closed.

local util = require("rex-rpc.util")

local M = {}

M.AGENTS = {
  {
    key = "antigravity",
    label = "Antigravity",
    icon = "antigravity",
    bins = { "agy", "antigravity" },
    packages = { "antigravity", "\\agy\\", "/agy/" },
    titles = { "^agy$", "^antigravity", "antigravity" },
  },
  {
    key = "claude",
    label = "Claude Code",
    icon = "claude",
    bins = { "claude", "claude-code" },
    packages = { "@anthropic%-ai/claude%-code", "claude%-code", "/%.claude/" },
    titles = { "^claude$", "claude code", "^✳%s*claude", "^●%s*claude" },
  },
  {
    key = "copilot",
    label = "GitHub Copilot",
    icon = "copilot",
    bins = { "copilot", "github-copilot-cli" },
    packages = { "@github/copilot", "github%-copilot%-cli", "copilot%-shim" },
    titles = { "^copilot$", "github copilot" },
  },
  {
    key = "grok",
    label = "Grok",
    icon = "grok",
    bins = { "grok", "grok-cli" },
    packages = { "grok%-cli", "@vibe%-kit/grok", "@xai/grok" },
    titles = { "^grok$", "grok cli" },
  },
  {
    key = "opencode",
    label = "OpenCode",
    icon = "opencode",
    bins = { "opencode" },
    packages = { "opencode%-ai", "/opencode", "\\opencode" },
    titles = { "^opencode$", "^opencode%s" },
  },
  {
    key = "pi",
    label = "Pi",
    icon = "pi",
    bins = { "pi" },
    packages = { "pi%-coding%-agent", "@mariozechner/pi", "[\\/]pi%.js", "[\\/]pi[\\/]" },
    titles = { "^pi$", "^pi%s*[%-—·:]", "^π%s" },
  },
  {
    key = "codex",
    label = "OpenAI Codex",
    icon = "codex",
    bins = { "codex" },
    packages = { "@openai/codex", "openai%-codex" },
    titles = { "^codex$", "openai codex" },
  },
  {
    key = "gemini",
    label = "Gemini CLI",
    icon = "gemini",
    bins = { "gemini", "gemini-cli" },
    packages = { "@google/gemini%-cli", "gemini%-cli" },
    titles = { "^gemini$", "gemini cli", "^✦%s*gemini" },
  },
  {
    key = "cursor",
    label = "Cursor Agent",
    icon = "cursor",
    bins = { "cursor-agent" },
    packages = { "cursor%-agent", "@cursor/agent" },
    titles = { "^cursor%-agent$", "cursor agent" },
  },
  {
    key = "aider",
    label = "Aider",
    icon = "aider",
    bins = { "aider" },
    packages = { "aider%-chat", "[\\/]aider" },
    titles = { "^aider$", "^aider%s" },
  },
  {
    key = "amp",
    label = "Amp",
    icon = "amp",
    bins = { "amp" },
    packages = { "@sourcegraph/amp", "amp%-cli" },
    titles = { "^amp$", "sourcegraph amp" },
  },
  {
    key = "crush",
    label = "Crush",
    icon = "crush",
    bins = { "crush" },
    packages = { "@charmland/crush", "[\\/]crush" },
    titles = { "^crush$", "charm crush" },
  },
  {
    key = "qwen",
    label = "Qwen Code",
    icon = "qwen",
    bins = { "qwen", "qwen-code" },
    packages = { "qwen%-code", "@qwen%-code" },
    titles = { "^qwen$", "qwen code" },
  },
  {
    key = "droid",
    label = "Droid",
    icon = "droid",
    bins = { "droid" },
    packages = { "@factory/droid", "factory%-droid" },
    titles = { "^droid$", "factory droid" },
  },
  {
    key = "kiro",
    label = "Kiro",
    icon = "kiro",
    bins = { "kiro", "kiro-cli" },
    packages = { "kiro%-cli", "[\\/]kiro" },
    titles = { "^kiro$", "kiro cli" },
  },
}

local SHELLS = {
  pwsh = "PowerShell",
  powershell = "PowerShell",
  cmd = "Command Prompt",
  zsh = "Zsh",
  bash = "Bash",
  sh = "Shell",
  fish = "Fish",
  nu = "Nushell",
  elvish = "Elvish",
  xonsh = "Xonsh",
  tcsh = "tcsh",
  csh = "csh",
  dash = "Dash",
  ksh = "KornShell",
}

local TOOLS = {
  nvim = "Neovim",
  vim = "Vim",
  hx = "Helix",
  helix = "Helix",
  nano = "Nano",
  emacs = "Emacs",
  lazygit = "Lazygit",
  gitui = "GitUI",
  tig = "Tig",
  htop = "htop",
  btop = "btop",
  top = "top",
  ssh = "SSH",
  docker = "Docker",
  kubectl = "kubectl",
  k9s = "K9s",
  yazi = "Yazi",
  lf = "lf",
  ranger = "Ranger",
  tmux = "tmux",
  zellij = "Zellij",
}

local RUNTIMES = {
  node = true,
  bun = true,
  deno = true,
  python = true,
  python3 = true,
  ruby = true,
  npx = true,
  pnpm = true,
  yarn = true,
}

local WSL_DISTRO_LAUNCHERS = {
  ubuntu = "Ubuntu",
  ubuntu1804 = "Ubuntu 18.04",
  ubuntu2004 = "Ubuntu 20.04",
  ubuntu2204 = "Ubuntu 22.04",
  ubuntu2404 = "Ubuntu 24.04",
  debian = "Debian",
  kali = "Kali Linux",
  ["kali-linux"] = "Kali Linux",
  arch = "Arch Linux",
  archlinux = "Arch Linux",
  alpine = "Alpine",
  fedora = "Fedora",
  opensuse = "openSUSE",
  ["opensuse-leap"] = "openSUSE",
  ["opensuse-tumbleweed"] = "openSUSE",
  pengwin = "Pengwin",
  oraclelinux = "Oracle Linux",
}

-- PID -> command line cache (bounded so memory stays tiny)
local pid_cmdline_cache = {}
local pid_cache_count = 0
local cached_default_wsl_distro = nil
local wsl_distro_queried = false

local function strip_exe(name)
  if not name or name == "" then return "" end
  local base = name:match("([^\\/]+)$") or name
  base = base:lower()
  base = base:gsub("%.exe$", ""):gsub("%.cmd$", ""):gsub("%.ps1$", ""):gsub("%.bat$", "")
  return base
end

local function get_process_cmdline(pid)
  if not pid or pid <= 0 then return nil end
  local cached = pid_cmdline_cache[pid]
  if cached ~= nil then
    return cached ~= false and cached or nil
  end

  local cmdline = nil
  if util.IS_WINDOWS then
    local ps_cmd = "(Get-CimInstance Win32_Process -Filter 'ProcessId=" .. tostring(pid) .. "').CommandLine"
    local r = rex.exec(
      { "powershell.exe", "-NoProfile", "-NonInteractive", "-Command", ps_cmd },
      { timeout = 3 }
    )
    if r and r.ok and r.stdout then
      local s = r.stdout:match("^%s*(.-)%s*$")
      if s ~= "" then cmdline = s end
    end
  else
    local r = rex.exec({ "/bin/ps", "-p", tostring(pid), "-o", "args=" }, { timeout = 2 })
    if r and r.ok and r.stdout then
      local s = r.stdout:match("^%s*(.-)%s*$")
      if s ~= "" then cmdline = s end
    end
  end

  if pid_cache_count > 256 then
    pid_cmdline_cache = {}
    pid_cache_count = 0
  end
  pid_cmdline_cache[pid] = cmdline or false
  pid_cache_count = pid_cache_count + 1
  return cmdline
end

local function get_default_wsl_distro()
  if not util.IS_WINDOWS then return nil end
  if wsl_distro_queried then return cached_default_wsl_distro end
  wsl_distro_queried = true

  local r = rex.exec(
    { "reg.exe", "query", "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Lxss", "/v", "DefaultDistribution" },
    { timeout = 2 }
  )
  if not (r and r.ok and r.stdout) then return nil end
  local guid = r.stdout:match("DefaultDistribution%s+REG_SZ%s+({[%w%-]+})")
  if not guid then return nil end

  local r2 = rex.exec(
    { "reg.exe", "query", "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Lxss\\" .. guid, "/v", "DistributionName" },
    { timeout = 2 }
  )
  if r2 and r2.ok and r2.stdout then
    local distro = r2.stdout:match("DistributionName%s+REG_SZ%s+([^\r\n]+)")
    if distro then
      cached_default_wsl_distro = distro:match("^%s*(.-)%s*$")
    end
  end
  return cached_default_wsl_distro
end

local function all_agents(settings)
  local list = {}
  if settings and type(settings.custom_agents) == "table" then
    for _, a in ipairs(settings.custom_agents) do
      list[#list + 1] = a
    end
  end
  for _, a in ipairs(M.AGENTS) do
    list[#list + 1] = a
  end
  return list
end

local function match_agent_by_bin(bin_name, agents)
  if not bin_name or bin_name == "" then return nil end
  for _, agent in ipairs(agents) do
    if agent.bins then
      for _, b in ipairs(agent.bins) do
        if bin_name == b:lower() then
          return agent
        end
      end
    end
  end
  return nil
end

local function match_agent_by_path_or_cmdline(text, agents)
  if not text or text == "" then return nil end
  local low = text:lower()
  for _, agent in ipairs(agents) do
    if agent.packages then
      for _, pat in ipairs(agent.packages) do
        if low:find(pat) then
          return agent
        end
      end
    end
    if agent.bins then
      for _, b in ipairs(agent.bins) do
        local bl = b:lower():gsub("%-", "%%-")
        if low:find("[\\/\"\']" .. bl .. "%.?j?s?[\"\'%s]")
          or low:find("[\\/]" .. bl .. "$")
          or low:find("[\\/]" .. bl .. "%.exe")
          or low:find("[\\/]" .. bl .. "%.cmd")
          or low:find("%s" .. bl .. "$")
          or low:find("%s" .. bl .. "%s")
        then
          return agent
        end
      end
    end
  end
  return nil
end

local function is_generic_shell_title(title)
  if not title or title == "" then return true end
  local low = title:lower():match("^%s*(.-)%s*$")
  if low == "" then return true end
  if low:find("windows\\system32\\cmd%.exe")
    or low:find("windowspowershell")
    or low:find("pwsh%.exe")
    or low:find("wsl%.exe")
  then
    return true
  end
  return false
end

local function match_agent_by_title(title, agents)
  if is_generic_shell_title(title) then return nil end
  local low = title:lower():match("^%s*(.-)%s*$")
  for _, agent in ipairs(agents) do
    if agent.titles then
      for _, pat in ipairs(agent.titles) do
        if low:find(pat) then
          return agent
        end
      end
    end
  end
  return nil
end

local function detect_wsl(proc_info)
  if not util.IS_WINDOWS or not proc_info then return false, nil, nil end

  local candidates = {}
  if proc_info.foreground then candidates[#candidates + 1] = proc_info.foreground end
  if proc_info.ancestors then
    for _, a in ipairs(proc_info.ancestors) do candidates[#candidates + 1] = a end
  end
  if proc_info.child then candidates[#candidates + 1] = proc_info.child end

  for _, p in ipairs(candidates) do
    local bin = strip_exe(p.name)
    local path_low = (p.path or ""):lower()
    if bin == "wsl" or bin == "wslhost" or (bin == "bash" and path_low:find("windows\\system32\\bash%.exe")) then
      local cmdline = get_process_cmdline(p.pid)
      local distro = nil
      if cmdline then
        distro = cmdline:match("%s%-d%s+([%w%.%-_]+)")
          or cmdline:match("%s%-%-distribution%s+([%w%.%-_]+)")
      end
      if not distro then
        distro = get_default_wsl_distro()
      end
      return true, distro, cmdline
    end
    if WSL_DISTRO_LAUNCHERS[bin] then
      return true, WSL_DISTRO_LAUNCHERS[bin], get_process_cmdline(p.pid)
    end
  end

  return false, nil, nil
end

local function extract_wsl_folder_from_title(title)
  if not title or title == "" then return nil end
  -- Typical bash/zsh title inside WSL: "user@host: ~/code/app" or "user@host:/home/user/app"
  local path = title:match("[%w_%-%.]+@[%w_%-%.]+:%s*(.+)$")
  if path then
    path = path:match("^%s*(.-)%s*$")
    if path == "~" then return "~" end
    return util.basename(path)
  end
  return nil
end

local function resolve_folder(proc_info, pwd_url, title, in_wsl)
  if in_wsl then
    if pwd_url and pwd_url ~= "" then
      return util.basename(pwd_url)
    end
    local from_title = extract_wsl_folder_from_title(title)
    if from_title then return from_title end
  end

  local candidates = {}
  if proc_info and proc_info.foreground and proc_info.foreground.cwd and proc_info.foreground.cwd ~= "" then
    candidates[#candidates + 1] = proc_info.foreground.cwd
  end
  if pwd_url and pwd_url ~= "" then
    candidates[#candidates + 1] = pwd_url
  end
  if proc_info and proc_info.ancestors then
    for i = #proc_info.ancestors, 1, -1 do
      local acwd = proc_info.ancestors[i].cwd
      if acwd and acwd ~= "" then
        candidates[#candidates + 1] = acwd
      end
    end
  end
  if proc_info and proc_info.child and proc_info.child.cwd and proc_info.child.cwd ~= "" then
    candidates[#candidates + 1] = proc_info.child.cwd
  end

  if #candidates == 0 then return nil end

  -- Prefer the most specific non-home project directory if available
  for _, c in ipairs(candidates) do
    local norm = (util.normalize_path(c) or ""):lower()
    local is_sys32 = in_wsl and (norm:find("windows\\system32$") ~= nil)
    if not is_sys32 and not util.is_home_dir(c) then
      return util.basename(c)
    end
  end
  if in_wsl then return nil end
  return "~"
end

local function asset_url(settings, size_dir, key)
  if not key then return nil end
  if key:match("^https?://") then return key end
  local base = (settings and settings.asset_base_url)
    or "https://raw.githubusercontent.com/abutalebco/rex-rpc/main/assets"
  base = base:gsub("/+$", "")
  return base .. "/" .. size_dir .. "/" .. key .. ".png"
end

local function build_state_line(...)
  local clean = {}
  for i = 1, select("#", ...) do
    local p = select(i, ...)
    if p and p ~= "" then
      clean[#clean + 1] = p
    end
  end
  if #clean == 0 then return nil end
  local s = table.concat(clean, " · ")
  if #s < 2 then s = s .. " " end
  if #s > 128 then s = s:sub(1, 125) .. "..." end
  return s
end

local function match_agent_from_program_status(pstatus, agents)
  if not pstatus or type(pstatus.records) ~= "table" then return nil end
  for i = #pstatus.records, 1, -1 do
    local rec = pstatus.records[i]
    local app = strip_exe(rec.effective_app or rec.app or "")
    if app ~= "" then
      local a = match_agent_by_bin(app, agents) or match_agent_by_path_or_cmdline(app, agents)
      if a then return a, rec.state end
    end
  end
  return nil, nil
end

function M.build_idle_presence(settings)
  return {
    signature = "idle",
    kind = "idle",
    label = "Idle",
    details = "Idle",
    state = "No open tabs",
    large_image = asset_url(settings, "large", "rex-idle"),
    large_text = "Rex Terminal — Idle",
    small_image = nil,
    small_text = nil,
  }
end

local function call_terminal_method(session_id, block_id, short_method)
  local ok, res = pcall(rex.call, "block.method", {
    session_id = session_id,
    block_id = block_id,
    method = short_method,
  })
  if ok and type(res) == "table" then
    return res
  end
  return nil
end

function M.detect_block(block, tab_ctx, settings)
  local tab_index = tab_ctx and tab_ctx.tab_index or 1
  local tab_total = tab_ctx and tab_ctx.tab_total or 1
  local window_label = tab_ctx and tab_ctx.window_label or nil
  local tab_part = nil
  if settings.show_tab_count ~= false and tab_total >= 1 then
    tab_part = string.format("Tab %d of %d", tab_index, tab_total)
  end

  -- Non-terminal Rex block flavors (File Browser, Viewer, Onboarding, Audio, Tunnel)
  if not block or block.creator_name ~= "com.superlogical.terminal" then
    local flavor = block and block.flavor or ""
    local details = "In Rex"
    if flavor == "com.superlogical.fs.browser" then
      details = "Browsing Files"
    elseif flavor == "com.superlogical.viewer.file" then
      details = "Viewing File"
    elseif flavor:find("^com%.superlogical%.onboarding") then
      details = "In Rex Onboarding"
    elseif flavor:find("^com%.superlogical%.tunnel") then
      details = "Forwarding Ports"
    end
    return {
      signature = "block:" .. flavor .. ":" .. tostring(tab_index),
      kind = "rex_block",
      label = details,
      details = details,
      state = build_state_line(tab_part),
      large_image = asset_url(settings, "large", "rex"),
      large_text = "Rex Terminal",
      small_image = nil,
      small_text = nil,
    }
  end

  local session_id = tab_ctx.session_id
  local block_id = block.block_id

  local proc_info = call_terminal_method(session_id, block_id, "process")
  local title_res = call_terminal_method(session_id, block_id, "title")
  local pwd_res = call_terminal_method(session_id, block_id, "pwd")
  local pstatus_res = call_terminal_method(session_id, block_id, "program_status")

  local title_text = title_res and title_res.title or nil
  local pwd_url = pwd_res and pwd_res.pwd or nil

  local agents = all_agents(settings)
  local in_wsl, wsl_distro, wsl_cmdline = detect_wsl(proc_info)

  local folder_part = nil
  if settings.show_folder ~= false then
    folder_part = resolve_folder(proc_info, pwd_url, title_text, in_wsl)
  end

  -- 1. Check WSL state on Windows
  if in_wsl then
    local wsl_agent = match_agent_from_program_status(pstatus_res, agents)
      or match_agent_by_title(title_text, agents)
      or match_agent_by_path_or_cmdline(wsl_cmdline, agents)

    if wsl_agent then
      local wsl_tag = wsl_distro and ("WSL (" .. wsl_distro .. ")") or "WSL"
      return {
        signature = "wsl-agent:" .. wsl_agent.key .. ":" .. tostring(block_id),
        kind = "agent",
        in_wsl = true,
        wsl_distro = wsl_distro,
        agent_key = wsl_agent.key,
        label = wsl_agent.label,
        details = "Using " .. wsl_agent.label,
        state = build_state_line("WSL", folder_part, tab_part),
        large_image = asset_url(settings, "large", wsl_agent.icon),
        large_text = wsl_agent.label,
        small_image = asset_url(settings, "small", "wsl"),
        small_text = wsl_tag .. " · Rex Terminal",
      }
    end

    local details = wsl_distro and ("In WSL · " .. wsl_distro) or "In WSL"
    local large_text = wsl_distro and ("WSL — " .. wsl_distro) or "Windows Subsystem for Linux"
    return {
      signature = "wsl:" .. tostring(wsl_distro or "default") .. ":" .. tostring(block_id),
      kind = "wsl",
      in_wsl = true,
      wsl_distro = wsl_distro,
      label = details,
      details = details,
      state = build_state_line(folder_part, tab_part),
      large_image = asset_url(settings, "large", "wsl"),
      large_text = large_text,
      small_image = asset_url(settings, "small", "rex"),
      small_text = "Rex Terminal" .. (tab_part and (" · " .. tab_part) or ""),
    }
  end

  -- 2. Check program_status, foreground process, script field, title, wrapper cmdline, and ancestors
  local fg = proc_info and (proc_info.foreground or proc_info.child) or nil
  local fg_bin = fg and strip_exe(fg.name) or ""
  local fg_combined = fg
    and table.concat({ fg.path or "", fg.invoked_path or "", fg.argv0 or "", fg.script or "" }, " ")
    or ""

  local agent = match_agent_from_program_status(pstatus_res, agents)
  if not agent then
    agent = match_agent_by_bin(fg_bin, agents)
  end
  if not agent then
    agent = match_agent_by_path_or_cmdline(fg_combined, agents)
  end
  if not agent then
    agent = match_agent_by_title(title_text, agents)
  end
  if not agent and fg and RUNTIMES[fg_bin] and (not fg.script or fg.script == "") then
    local cmdline = get_process_cmdline(fg.pid)
    agent = match_agent_by_path_or_cmdline(cmdline, agents)
  end
  if not agent and proc_info and proc_info.ancestors then
    for i = #proc_info.ancestors, 1, -1 do
      local anc = proc_info.ancestors[i]
      local abin = strip_exe(anc.name)
      local acombined = table.concat({ anc.path or "", anc.argv0 or "", anc.script or "" }, " ")
      agent = match_agent_by_bin(abin, agents) or match_agent_by_path_or_cmdline(acombined, agents)
      if not agent and RUNTIMES[abin] and (not anc.script or anc.script == "") then
        agent = match_agent_by_path_or_cmdline(get_process_cmdline(anc.pid), agents)
      end
      if agent then break end
    end
  end

  if agent then
    local small_tip = "Rex Terminal"
    if window_label and not window_label:find("^Window %x+$") then
      small_tip = "Rex · " .. window_label
    elseif tab_part then
      small_tip = "Rex · " .. tab_part
    end
    return {
      signature = "agent:" .. agent.key .. ":" .. tostring(block_id),
      kind = "agent",
      agent_key = agent.key,
      label = agent.label,
      details = "Using " .. agent.label,
      state = build_state_line(folder_part, tab_part),
      large_image = asset_url(settings, "large", agent.icon),
      large_text = agent.label,
      small_image = asset_url(settings, "small", "rex"),
      small_text = small_tip,
    }
  end

  -- 3. Known CLI tools (Neovim, Lazygit, SSH, Docker, etc.)
  if TOOLS[fg_bin] then
    local tool_label = TOOLS[fg_bin]
    return {
      signature = "tool:" .. fg_bin .. ":" .. tostring(block_id),
      kind = "tool",
      label = tool_label,
      details = "In " .. tool_label,
      state = build_state_line(folder_part, tab_part),
      large_image = asset_url(settings, "large", "rex"),
      large_text = "Rex Terminal",
      small_image = asset_url(settings, "small", "terminal"),
      small_text = tool_label .. (tab_part and (" · " .. tab_part) or ""),
    }
  end

  -- 4. Native Shells (PowerShell, Zsh, Bash, Fish, Nushell, Cmd, etc.)
  local shell_label = SHELLS[fg_bin]
  if not shell_label and proc_info and proc_info.child then
    shell_label = SHELLS[strip_exe(proc_info.child.name)]
  end
  shell_label = shell_label or (fg_bin ~= "" and fg_bin or "Terminal")

  return {
    signature = "shell:" .. shell_label .. ":" .. tostring(block_id),
    kind = "shell",
    label = shell_label,
    details = "In " .. shell_label,
    state = build_state_line(folder_part, tab_part),
    large_image = asset_url(settings, "large", "rex"),
    large_text = "Rex Terminal",
    small_image = asset_url(settings, "small", "terminal"),
    small_text = shell_label .. (tab_part and (" · " .. tab_part) or ""),
  }
end

return M
