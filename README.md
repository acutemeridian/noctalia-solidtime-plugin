# Solidtime Plugin for Noctalia

A [Noctalia](https://noctalia.dev) v5 plugin (`acutemeridian/solidtime`) that integrates with [solidtime](https://www.solidtime.io) to display your active running timer in the Noctalia bar and let you pause, resume, switch, or start timers without leaving your desktop.

## Features

- **Live Bar Widget (`acutemeridian/solidtime:bar`)**:
  - Displays the active timer icon, live `HH:MM:SS` elapsed clock (updated every second locally without hammering the API), and optional task/project label.
  - Adapts to horizontal and vertical Noctalia bars.
  - Hover tooltip shows status, elapsed time, project, task description, and click hints.
  - Configurable left-click and right-click actions (toggle panel vs. instant pause/resume).
- **Quick Pause & Resume**:
  - **Pause** stops the active Solidtime entry (`PUT /api/v1/organizations/{org}/time-entries/{id}`) and remembers its description, project, task, tags, and billable flag locally in `noctalia.pluginDataDir()`.
  - **Resume** starts a fresh Solidtime entry (`POST /api/v1/organizations/{org}/time-entries`) with the exact same metadata so your time blocks stay accurate.
- **Interactive Panel (`acutemeridian/solidtime:panel`)**:
  - View the current or paused timer with one-click Pause / Resume / Clear.
  - Quick-start a new timer with a description and project selector.
  - Browse recent time entries and restart any of them in one click.
- **Hyprland Keybind / IPC Support**:
  - Trigger `toggle`, `pause`, `resume`, `refresh`, or `start` directly via `noctalia msg plugin`.

## Installation (CachyOS / Hyprland)

1. Link (or copy) this directory into your local Noctalia plugins folder:

   ```bash
   mkdir -p ~/.local/share/noctalia/plugins
   ln -s . ~/.local/share/noctalia/plugins/solidtime
   ```

2. Reload Noctalia and enable the plugin:

   ```bash
   noctalia msg config-reload
   noctalia msg plugins enable acutemeridian/solidtime
   ```

3. Add the bar widget `acutemeridian/solidtime:bar` to your bar in **Noctalia Settings → Bar** (or add `"acutemeridian/solidtime:bar"` to your bar widget list in `~/.config/noctalia/settings.toml`).

## Configuration

Open **Noctalia Settings → Plugins → Solidtime** (or click the widget while unconfigured):

| Setting | Default | Description |
| :--- | :--- | :--- |
| **Solidtime URL** | `https://app.solidtime.io` | Base URL of Solidtime Cloud or your self-hosted instance. |
| **API Token** | *(empty)* | Personal API access token from Solidtime **Profile Settings → API Tokens**. |
| **Organization ID** | *(empty)* | Optional UUID override (leave blank to auto-select your first membership). |
| **Poll Interval** | `15`s | Background API sync interval in seconds (`5`–`300`). |
| **Left-Click Action** | `Open Timer Panel` | Choose `Open Timer Panel` or `Pause / Resume Timer` (right-click does the opposite). |
| **Show Task Label** | `true` | Show the task description or project name beside the elapsed clock. |
| **Max Task Label Length** | `24` | Character limit before truncating the bar label. |
| **Hide When Idle** | `false` | Hide the bar widget when no timer is running or paused. |

## Hyprland Keybinds (IPC)

You can bind quick pause/resume or panel toggling in `~/.config/hypr/hyprland.conf`:

```ini
# Toggle pause / resume on your Solidtime timer
bind = $mainMod, T, exec, noctalia msg plugin acutemeridian/solidtime:service all toggle

# Toggle the Solidtime popup panel
bind = $mainMod SHIFT, T, exec, noctalia msg panel-toggle acutemeridian/solidtime:panel
```

Available IPC events for `acutemeridian/solidtime:service` (target `all`):
- `toggle` — Pause if running, resume last/recent entry if idle
- `pause` — Stop the currently running timer
- `resume` — Resume the last paused (or most recent) timer
- `refresh` — Force an immediate sync with Solidtime
- `start` — Start a new timer with a description or JSON payload

## Development & Linting

Validate the manifest, translations, and settings references with Noctalia's built-in linter:

```bash
noctalia plugins lint .
```
