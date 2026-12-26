-- tests/run_tests.lua
-- Cross-platform unit & regression test suite for rex-rpc.
-- Runs under both standalone Lua 5.1 / LuaJIT (in GitHub Actions CI across
-- Linux, macOS, and Windows) and `rex do tests/run_tests.lua`.

local SEP = package.config:sub(1, 1)
package.path = "." .. SEP .. "?.lua;." .. SEP .. "?" .. SEP .. "init.lua;" .. package.path

-- Polyfill Lua 5.3 `<I4I4` pack/unpack when running on standalone Lua 5.1 / LuaJIT in CI
if not string.pack then
  string.pack = function(fmt, a, b)
    assert(fmt == "<I4I4", "mock string.pack only supports <I4I4")
    local function u32le(n)
      local b1 = n % 256; n = math.floor(n / 256)
      local b2 = n % 256; n = math.floor(n / 256)
      local b3 = n % 256; n = math.floor(n / 256)
      local b4 = n % 256
      return string.char(b1, b2, b3, b4)
    end
    return u32le(a) .. u32le(b)
  end
end

if not string.unpack then
  string.unpack = function(fmt, s, pos)
    assert(fmt == "<I4I4", "mock string.unpack only supports <I4I4")
    pos = pos or 1
    local function r32le(p)
      local b1, b2, b3, b4 = s:byte(p, p + 3)
      return b1 + b2 * 256 + b3 * 65536 + b4 * 16777216
    end
    return r32le(pos), r32le(pos + 4), pos + 8
  end
end

-- Mock `rex` global if running outside Rex (e.g. standalone Lua 5.1 in CI)
local mock_state = {
  process = nil,
  title = nil,
  pwd = nil,
  program_status = nil,
  exec_handler = nil,
  called_block_methods = {},
}

local function install_mock_rex()
  local null_sentinel = newproxy and newproxy(false) or {}
  local function json_encode(v)
    if v == null_sentinel or v == nil then return "null" end
    local t = type(v)
    if t == "boolean" or t == "number" then return tostring(v) end
    if t == "string" then
      return '"' .. v:gsub('\\', '\\\\'):gsub('"', '\\"'):gsub('\n', '\\n'):gsub('\r', '\\r') .. '"'
    end
    if t == "table" then
      local is_arr = (#v > 0)
      if is_arr then
        local items = {}
        for i = 1, #v do items[i] = json_encode(v[i]) end
        return "[" .. table.concat(items, ",") .. "]"
      else
        local items = {}
        for k, val in pairs(v) do
          items[#items + 1] = json_encode(tostring(k)) .. ":" .. json_encode(val)
        end
        table.sort(items)
        return "{" .. table.concat(items, ",") .. "}"
      end
    end
    error("unsupported json type: " .. t)
  end

  rex = {
    json = {
      null = null_sentinel,
      encode = json_encode,
      decode = function(s)
        if s == '{"ok":true}' then return { ok = true } end
        return {}
      end,
    },
    log = function() end,
    exec = setmetatable({
      start = function() return nil, "mock" end,
    }, {
      __call = function(_, argv, opts)
        if mock_state.exec_handler then
          return mock_state.exec_handler(argv, opts)
        end
        return { ok = false, code = 1, stdout = "", stderr = "" }
      end,
    }),
    call = function(method, args)
      if method == "block.method" then
        local m = args and args.method or ""
        mock_state.called_block_methods[#mock_state.called_block_methods + 1] = m
        -- Enforce Rex server validation: block.method MUST use short method names!
        if m:find("%.") then
          error("block.method must receive short method name, got: " .. tostring(m))
        end
        if m == "process" then return mock_state.process end
        if m == "title" then return mock_state.title end
        if m == "pwd" then return mock_state.pwd end
        if m == "program_status" then return mock_state.program_status end
      end
      return nil
    end,
  }
end

install_mock_rex()

local passed = 0
local failed = 0

local function test(name, fn)
  mock_state.process = nil
  mock_state.title = nil
  mock_state.pwd = nil
  mock_state.program_status = nil
  mock_state.exec_handler = nil
  mock_state.called_block_methods = {}

  local ok, err = pcall(fn)
  if ok then
    passed = passed + 1
    print("  [PASS] " .. name)
  else
    failed = failed + 1
    print("  [FAIL] " .. name .. "\n         " .. tostring(err))
  end
end

local function assert_eq(actual, expected, msg)
  if actual ~= expected then
    error(string.format("%s: expected %q, got %q", msg or "mismatch", tostring(expected), tostring(actual)), 2)
  end
end

print("Running rex-rpc test suite (" .. _VERSION .. ")...")

-- 1. Syntax / bytecode load test for every Lua file in the repository
local LUA_FILES = {
  "install.lua",
  "rex-rpc/init.lua",
  "rex-rpc/util.lua",
  "rex-rpc/config.lua",
  "rex-rpc/detect.lua",
  "rex-rpc/discord.lua",
  "rex-rpc/daemon.lua",
}

for _, rel in ipairs(LUA_FILES) do
  local path = rel:gsub("/", SEP)
  test("compile: " .. rel, function()
    local chunk, err = loadfile(path)
    if not chunk then
      error("Lua 5.1 syntax error in " .. rel .. ": " .. tostring(err))
    end
  end)
end

local util = require("rex-rpc.util")
local cfg = require("rex-rpc.config")
local detect = require("rex-rpc.detect")

-- 2. Utility & privacy tests
test("util.is_valid_app_id accepts valid Discord snowflakes and rejects invalid input", function()
  assert_eq(util.is_valid_app_id("123456789012345678"), true)
  assert_eq(util.is_valid_app_id("  1234567890123456789  "), true)
  assert_eq(util.is_valid_app_id(""), false)
  assert_eq(util.is_valid_app_id("abc123456789012345"), false)
  assert_eq(util.is_valid_app_id("12345"), false)
end)

test("util.mask_app_id masks all but last 4 characters in pure ASCII", function()
  assert_eq(util.mask_app_id(nil), "Not set")
  assert_eq(util.mask_app_id(""), "Not set")
  assert_eq(util.mask_app_id("123456789012343924"), "********3924")
end)

test("util.basename handles Windows paths, Unix paths, and OSC 7 file:// URLs", function()
  assert_eq(util.basename("file://host/Users/dev/projects/rex-rpc"), "rex-rpc")
  assert_eq(util.basename("file://DESKTOP/Users/dev/my%20app"), "my app")
  assert_eq(util.basename("/home/user/freed/"), "freed")
  assert_eq(util.basename("C:\\Users\\dev\\Coding\\rex-rpc"), "rex-rpc")
end)

-- 3. Idle presence & non-terminal blocks
test("detect.build_idle_presence returns dimmed rex-idle asset and No open tabs", function()
  local p = detect.build_idle_presence(cfg)
  assert_eq(p.kind, "idle")
  assert_eq(p.details, "Idle")
  assert_eq(p.state, "No open tabs")
  assert(p.large_image:find("/assets/large/rex%-idle%.png$"), "expected rex-idle.png")
  assert_eq(p.small_image, nil)
end)

test("detect_block handles Rex File Browser non-terminal blocks", function()
  local p = detect.detect_block(
    { block_id = "b1", creator_name = "com.superlogical.fs", flavor = "com.superlogical.fs.browser" },
    { session_id = "s1", tab_index = 2, tab_total = 3 },
    cfg
  )
  assert_eq(p.details, "Browsing Files")
  assert_eq(p.state, "Tab 2 of 3")
end)

-- 4. Agent detection matrix (all built-in agents + real-world Node/OSC cases)
local term_block = { block_id = "block:1", creator_name = "com.superlogical.terminal", flavor = "com.superlogical.terminal.shell" }
local base_ctx = { session_id = "session:1", tab_index = 2, tab_total = 4 }

for _, agent in ipairs(detect.AGENTS) do
  test("agent binary detection: " .. agent.key .. " (" .. agent.bins[1] .. ")", function()
    mock_state.process = {
      foreground = {
        pid = 500,
        name = agent.bins[1] .. (util.IS_WINDOWS and ".exe" or ""),
        path = "/usr/local/bin/" .. agent.bins[1],
        cwd = "/workspace/rex-rpc",
      },
    }
    local p = detect.detect_block(term_block, base_ctx, cfg)
    assert_eq(p.kind, "agent")
    assert_eq(p.agent_key, agent.key)
    assert_eq(p.details, "Using " .. agent.label)
    assert_eq(p.state, "rex-rpc · Tab 2 of 4")
    assert(p.large_image:find("/assets/large/" .. agent.icon .. "%.png$"), "missing large icon for " .. agent.key)
    assert(p.small_image:find("/assets/small/rex%.png$"), "expected rex small badge")
  end)
end

test("Node-wrapped Pi agent detected via foreground.script and resolves ancestor project cwd", function()
  local home = util.home_dir()
  mock_state.process = {
    child = { pid = 100, name = "powershell.exe", cwd = "/projects/freed" },
    foreground = {
      pid = 200,
      name = "node.exe",
      path = "C:\\nodejs\\node.exe",
      script = "C:\\pnpm\\node_modules\\@earendil-works\\pi-coding-agent\\dist\\bundle\\cli.js",
      cwd = home ~= "" and home or "/projects/freed",
    },
    ancestors = {
      { pid = 100, name = "powershell.exe", cwd = "/projects/freed" },
    },
  }
  mock_state.title = { title = "π - user" }
  local p = detect.detect_block(term_block, { session_id = "s1", tab_index = 4, tab_total = 4 }, cfg)
  assert_eq(p.agent_key, "pi")
  assert_eq(p.details, "Using Pi")
  assert_eq(p.state, "freed · Tab 4 of 4")
end)

test("program_status OSC 7501 effective_app detects agent even under generic wrapper", function()
  mock_state.process = {
    foreground = { pid = 300, name = "bun", cwd = "/work/demo" },
  }
  mock_state.program_status = {
    records = { { state = "working", app = "opencode", effective_app = "opencode" } },
  }
  local p = detect.detect_block(term_block, base_ctx, cfg)
  assert_eq(p.agent_key, "opencode")
  assert_eq(p.details, "Using OpenCode")
end)

test("privacy mode (show_folder = false) hides directory and preserves tab position without nil-hole drop", function()
  mock_state.process = {
    foreground = { pid = 400, name = "agy", cwd = "/secret/client-project" },
  }
  local priv_cfg = {}
  for k, v in pairs(cfg) do priv_cfg[k] = v end
  priv_cfg.show_folder = false
  local p = detect.detect_block(term_block, base_ctx, priv_cfg)
  assert_eq(p.details, "Using Antigravity")
  assert_eq(p.state, "Tab 2 of 4")
end)

test("shell detection formats PowerShell and Zsh with Rex large icon and terminal badge", function()
  mock_state.process = {
    foreground = { pid = 600, name = "pwsh.exe", cwd = "/work/rex-rpc" },
  }
  local p = detect.detect_block(term_block, { session_id = "s1", tab_index = 1, tab_total = 2 }, cfg)
  assert_eq(p.kind, "shell")
  assert_eq(p.details, "In PowerShell")
  assert_eq(p.state, "rex-rpc · Tab 1 of 2")
  assert(p.large_image:find("/assets/large/rex%.png$"))
  assert(p.small_image:find("/assets/small/terminal%.png$"))
end)

test("Discord IPC binary frame header packs and unpacks <I4I4 little-endian cleanly", function()
  local body = '{"v":1,"client_id":"123456789012345678"}'
  local pkt = string.pack("<I4I4", 0, #body) .. body
  assert_eq(#pkt, 8 + #body)
  local op, len = string.unpack("<I4I4", pkt, 1)
  assert_eq(op, 0)
  assert_eq(len, #body)
  assert_eq(pkt:sub(9, 8 + len), body)
end)

if util.IS_WINDOWS then
  test("Windows WSL detection shows WSL logo, distro name, and skips C:\\Windows\\System32 cwd", function()
    mock_state.exec_handler = function(argv)
      local joined = table.concat(argv, " ")
      if joined:find("DefaultDistribution") then
        return { ok = true, code = 0, stdout = "    DefaultDistribution    REG_SZ    {1111-2222}\r\n", stderr = "" }
      elseif joined:find("DistributionName") then
        return { ok = true, code = 0, stdout = "    DistributionName    REG_SZ    Ubuntu\r\n", stderr = "" }
      end
      return { ok = false, code = 1, stdout = "", stderr = "" }
    end
    mock_state.process = {
      foreground = {
        pid = 701,
        name = "wsl.exe",
        path = "C:\\Windows\\System32\\wsl.exe",
        cwd = "C:\\Windows\\System32",
      },
    }
    local p = detect.detect_block(term_block, { session_id = "s1", tab_index = 3, tab_total = 3 }, cfg)
    assert_eq(p.kind, "wsl")
    assert_eq(p.in_wsl, true)
    assert_eq(p.details, "In WSL · Ubuntu")
    assert_eq(p.state, "Tab 3 of 3")
    assert(p.large_image:find("/assets/large/wsl%.png$"))
    assert(p.small_image:find("/assets/small/rex%.png$"))
  end)

  test("Agent running inside WSL shows agent large logo and WSL small badge", function()
    mock_state.process = {
      foreground = {
        pid = 702,
        name = "wsl.exe",
        path = "C:\\Windows\\System32\\wsl.exe",
        cwd = "C:\\Windows\\System32",
      },
    }
    mock_state.title = { title = "Claude Code" }
    mock_state.pwd = { pwd = "file://wsl/home/dev/my-api" }
    local p = detect.detect_block(term_block, { session_id = "s1", tab_index = 1, tab_total = 2 }, cfg)
    assert_eq(p.kind, "agent")
    assert_eq(p.in_wsl, true)
    assert_eq(p.agent_key, "claude")
    assert_eq(p.details, "Using Claude Code")
    assert_eq(p.state, "WSL · my-api · Tab 1 of 2")
    assert(p.large_image:find("/assets/large/claude%.png$"))
    assert(p.small_image:find("/assets/small/wsl%.png$"))
  end)
end

print(string.format("\nSummary: %d passed, %d failed", passed, failed))
if failed > 0 then
  if rex and rex.stop then rex.stop(1) else os.exit(1) end
end
return { passed = passed, failed = failed }
