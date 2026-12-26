<p align="center">
  <img src="assets/README-banner.png" alt="rex-rpc — Discord Rich Presence for Rex" width="100%" />
</p>

# rex-rpc

[![CI](https://github.com/abutalebco/rex-rpc/actions/workflows/ci.yml/badge.svg)](https://github.com/abutalebco/rex-rpc/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/abutalebco/rex-rpc?color=5865F2&label=release)](https://github.com/abutalebco/rex-rpc/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-green.svg)](LICENSE)

Discord Rich Presence for [Rex](https://www.superlogical.com/rex) — shows your active tab, AI coding agent, WSL distro, shell, or idle state in real time.

- **Pure Lua, zero binaries** — runs natively through Rex's built-in Lua runtime (`rex do`).
- **Agent-aware** — branded icons for **Antigravity**, **Claude Code**, **GitHub Copilot**, **Grok**, **OpenCode**, **Pi**, **Codex**, **Gemini CLI**, **Cursor Agent**, **Aider**, **Amp**, **Crush**, **Qwen Code**, **Droid**, and **Kiro** (including Node/Bun/Python-wrapped CLIs).
- **WSL state on Windows** — detects WSL tabs and distro names with the official WSL icon (plus agents running inside WSL).
- **Idle state** — switches to a dimmed idle presence whenever all tabs in your session are closed.
- **Interactive setup & privacy** — configure your Discord Application ID and toggle project folder visibility straight from the Rex Command Palette.

---

## Preview

<p align="center">
  <img src="docs/screenshots/antigravity.png" alt="Using Antigravity" width="32%" />
  <img src="docs/screenshots/opencode.png" alt="Using OpenCode" width="32%" />
  <img src="docs/screenshots/copilot.png" alt="Using GitHub Copilot" width="32%" />
</p>
<p align="center">
  <img src="docs/screenshots/pi.png" alt="Using Pi" width="32%" />
  <img src="docs/screenshots/wsl.png" alt="In WSL · Ubuntu" width="32%" />
  <img src="docs/screenshots/shell.png" alt="In PowerShell" width="32%" />
</p>
<p align="center">
  <img src="docs/screenshots/idle.png" alt="Idle — No open tabs" width="32%" />
</p>

---

## Install

Run a single command on **macOS** or **Windows**:

```sh
# macOS
curl -fsSL https://raw.githubusercontent.com/abutalebco/rex-rpc/main/install.lua | rex do -
```

```powershell
# Windows (PowerShell)
curl.exe -fsSL https://raw.githubusercontent.com/abutalebco/rex-rpc/main/install.lua | rex do -
```

Or from a local clone:

```sh
rex do ./install.lua
```

---

## Interactive Setup

1. Create a free Discord app named **Rex** at [discord.com/developers/applications](https://discord.com/developers/applications) and copy its **Application ID** *(no image uploads required — icons load automatically)*.
2. Open the Rex Command Palette (`Cmd+Shift+P` on macOS, `Ctrl+Shift+P` on Windows).
3. Run **`Discord RPC: Setup & Configure`**:
   - Paste your **Discord Application ID** *(saved locally in `rex-rpc/settings.json`, never logged or committed)*.
   - Choose whether to **show or hide your project folder name** *(ON by default, toggleable anytime)*.

---

## Detected States

| Active Tab | Details | Large Icon | Corner Badge |
| :--- | :--- | :--- | :--- |
| **AI Coding Agent** (`agy`, `claude`, `copilot`, `grok`, `opencode`, `pi`, `codex`, `gemini`, `cursor-agent`, `aider`, `amp`, `crush`, `qwen`, `droid`, `kiro`) | `Using <Agent>` | Agent logo | Rex |
| **WSL** *(Windows)* | `In WSL · <Distro>` | WSL logo | Rex |
| **Agent inside WSL** *(Windows)* | `Using <Agent>` · `WSL` | Agent logo | WSL |
| **Shell / CLI Tool** (`pwsh`, `zsh`, `bash`, `fish`, `nu`, `cmd`, `nvim`, `lazygit`, …) | `In <Shell / Tool>` | Rex logo | Terminal `>_` |
| **Idle** *(all tabs closed in session)* | `Idle` · `No open tabs` | Dimmed Rex logo | — |

---

## Command Palette Actions

All actions live under the **Discord RPC** category in Rex (`Cmd+Shift+P` / `Ctrl+Shift+P`), and can also be run via `rex do <action>`:

| Palette Action | CLI Equivalent | Description |
| :--- | :--- | :--- |
| **Discord RPC: Setup & Configure** | — | Interactive wizard & settings menu (App ID, folder privacy, tab count, on/off) |
| **Discord RPC: Set Application ID** | — | Update your Discord Application ID |
| **Discord RPC: Toggle Folder Name (Privacy)** | `rex do discord_rpc_toggle_folder` | Show or hide current working directory name |
| **Discord RPC: Toggle On/Off** | `rex do discord_rpc_toggle` | Enable or pause Discord Rich Presence |
| **Discord RPC: Status** | `rex do discord_rpc_status --json` | View connection status and detected tab presence |
| **Discord RPC: Restart Daemon** | `rex do discord_rpc_restart` | Reconnect to Discord IPC |
| **Discord RPC: Uninstall Plugin** | `rex do discord_rpc_uninstall` | Stop daemon, clean `init.lua`, and delete `rex-rpc` |

---

## Platform Support

- **Windows** — Tested with Rex for Windows & PowerShell / WSL2 (`\\.\pipe\discord-ipc-*`).
- **macOS** — Uses `/usr/bin/nc -U` (with `python3` fallback) against `$TMPDIR/discord-ipc-*`. *(Untested on physical macOS hardware — issues/PRs welcome!)*

## License

[MIT](LICENSE)

<p align="center">
  <img src="https://github.com/abutalebco/abutalebco/blob/main/Abutalebco_transparent.png?raw=true" width=500>
</p>
