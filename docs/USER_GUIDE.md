# Hyprland COSMIC Shell & Dotfiles: User Guide

A Wayland desktop environment combining **Hyprland** (Lua configuration with a scrolling layout) and **Quickshell** (a COSMIC Dark desktop shell), plus shell, terminal, editor, and Qt theming configs.

*(Historical note: Niri was used for a short time before switching to Hyprland's scrolling layout.)*

Configuration lives in `~/dotfiles/` and is symlinked into `~/.config/` and `~/.scripts/` by [`link.sh`](file:///home/mate/dotfiles/link.sh):
- Hyprland: [`config/hypr/`](file:///home/mate/dotfiles/config/hypr) -> `~/.config/hypr/`
- Desktop Shell: [`config/quickshell/`](file:///home/mate/dotfiles/config/quickshell) -> `~/.config/quickshell/`
- Scripts: [`scripts/`](file:///home/mate/dotfiles/scripts) -> `~/.scripts/`

---

## 1. Architecture Overview

```text
                       ┌───────────────────────────────────────────────┐
                       │          Hyprland Compositor (Lua API)        │
                       │  - Scrolling layout & column width rules      │
                       │  - Touchpad gestures & dynamic SUPER+F toggle │
                       │  - Window/layer rules & DPMS cursor recovery  │
                       └───────┬───────────────────────────────┬───────┘
                               │                               │
                Layer Shell IPC│                  Socket2 Events
                               ▼                               ▼
       ┌───────────────────────────────────────────────────────────────┐
       │                 Quickshell Desktop Shell (qs)                 │
       │  - Top Panel (Bar): 22 modular, reorderable widgets           │
       │  - Launcher (SUPER+Space) & Overview (SUPER+Tab)              │
       │  - Quick Settings (SUPER+,) & Notifications / OSD Toasts      │
       │  - Capture Studio (SUPER+Print) & Polkit Prompt               │
       │  - Multi-mode Background (slideshows, images, shaders, loops) │
       └───────────────────────────────────────────────────────────────┘
                               │
                  Separate systemd unit (hcs-lock.service)
                               ▼
       ┌───────────────────────────────────────────────────────────────┐
       │         Quickshell Lock Screen (lock.qml via lock.sh)         │
       │  - Dual parallel PAM: instant password + Howdy IR face scan   │
       │  - Blurred desktop wallpaper, clock, MPRIS pause, Suspend     │
       └───────────────────────────────────────────────────────────────┘
```

The shell is built with **Qt 6 / QML** via Quickshell and styled after **COSMIC Dark** ([`Theme.qml`](file:///home/mate/dotfiles/config/quickshell/Theme.qml)), integrating with NetworkManager, PipeWire, BlueZ, UPower, TLP, `hyprsunset`, and Evolution Data Server (EDS).

---

## 2. Managing the Environment & IPC

### Quick Commands

| Action | Command / Shortcut | Description |
|---|---|---|
| **Restart Shell + Reload Hyprland** | `SUPER + SHIFT + R` | Cleanly restarts the main Quickshell process and runs `hyprctl reload`. |
| **Restart Shell Only** | `~/.config/hypr/scripts/restart-shell.sh` | Restarts the main shell (`shell.qml`) without touching an active lock screen (`lock.qml`). |
| **View Shell Logs** | `qs log` | Displays live Quickshell output and runtime QML errors. |
| **Check Hyprland Config Errors** | `hyprctl configerrors` | Validates Hyprland Lua syntax. |
| **Hot Reload** | Save any existing file in `config/quickshell/` | Quickshell automatically reloads modified `.qml` files (new folders require `restart-shell.sh`). |
| **Lock Session** | `loginctl lock-session` or `~/.config/hypr/scripts/lock.sh` | Launches or signals `hcs-lock.service` (`qs -p ~/.config/quickshell/lock.qml`). |

### Shell IPC Reference

Invoke `IpcHandler` targets on the main shell with `qs ipc call <target> <method> [args]`:

- **Bar popups**: `bar toggle <name>` / `bar openWindow <name>` / `bar back` / `bar close` (e.g. `volume`, `network`, `bluetooth`, `clipboard`, `weather`, `calendar`, `background`, `display`, `layout`, `media`, `battery`, `stats`, `nightlight`, `caffeine`, `storage`, `privacy`, `notifications`)
- **Overlays & panels**: `launcher toggle|emoji|shell|open|close`, `overview toggle|open|close`, `quicksettings toggle|open|close`, `capture toggle|open|recordMenu|close|shot <mode>|snip <mode>`
- **Shortcut targets**: `clipboard toggle`, `notifications toggle`, `power toggle`, `picker color`
- **System & appearance**: `wallpaper next|prev|togglePause|setMode <m>|setFolder <p>|setImage <p>|setScene <id>|setPalette <id>|setSolidColor <hex>|screenUrls`, `nightlight toggle|auto|on|off`, `powerprofile cycle|saver|balanced|performance|auto`, `kbd cycle|toggle|set <level>`, `workspaces focus <selector>`
- **Settings app**: `settings toggle|open|close|page <id>|subpage <id> <sub>` (pages: `network`, `bluetooth`, `phone`, `appearance`, `background`, `panel`, `displays`, `sound`, `power`, `desktop`, `input`, `notifications`, `weather`, `apps`, `lock`, `about`)
- **Legacy settings aliases** (route into HCS Settings): `barsettings toggle|open|close|reset`, `opacity toggle|open|close|reset`, `theme toggle|open|close|reset|profile <name>|saveProfile <name>|deleteProfile <name>|listProfiles`
- **Weather**: `weather refresh`, `weather open [settings|location|bar|popup|units]`

Lock screen IPC (runs on the separate `lock.qml` instance):

```bash
qs -p ~/.config/quickshell/lock.qml ipc call lock <lock|lockForSleep|wakeFromSleep|isLocked|status>
```

---

## 3. Keybindings Reference

`SUPER` is the Windows / Super key.

### Applications & Desktop Shell

| Keybind | Action | Description |
|---|---|---|
| `SUPER + Space` | **App Launcher** | Search apps, evaluate math (`=`), run commands (`>`), search emojis (`:`), or open shell applets (`!`). |
| `SUPER + Tab` / `SUPER + W` | **Overview** | One row of workspace thumbnails per monitor (with a dashed **New** tile), the selected workspace's windows as live previews below, and a filter field. Click a thumbnail to show it, click it again (or double-click / `Enter`) to go there. Drag a window onto a thumbnail to move it there, or within the previews to reorder columns, stack or swap. Keys: `←`/`→` windows, `↑`/`↓` workspaces, `Alt+↑`/`↓` monitors. |
| `SUPER + ,` (Comma) | **Quick Settings** | Control center dropdown: battery header with capture/settings/power buttons, two pages of split tiles (swipe sideways, `←`/`→`, or click the dots), white volume/mic/brightness sliders (tap the icon to mute), and a compact media row. |
| `SUPER + N` | **Notification Center** | Notification history grouped per app (swipe a row to dismiss), Do Not Disturb toggle, Clear all. |
| `SUPER + .` (Period) | **Emoji Picker** | Opens the launcher directly in `:` emoji mode; Enter copies and pastes the emoji (`Shift + Enter` copies only). |
| `SUPER + SHIFT + C` | **Clipboard History** | `cliphist` manager with search and image previews. |
| `SUPER + SHIFT + P` | **Color Picker** | `hyprpicker` eyedropper; copies `#RRGGBB` hex to clipboard and shows an OSD preview. |
| `SUPER + Print` | **Capture Studio** | One toolbar for screenshots and recording: Region / Window / Screen, color picker, after-shot action (Copy / Save / Annotate), delay and recording audio (click to cycle), camera to shoot (`Enter`), red dot to record (`V`) or stop. |
| `SUPER + L` | **Lock Screen** | Locks the session via `loginctl lock-session`. |
| `SUPER + CTRL + L` | **Power Menu** | Full-screen session menu: Lock, Suspend, Log out, Restart, Shut down. `←`/`→` to move, `Enter` to run; Log out / Restart / Shut down need a second press or a press-and-hold. |
| `SUPER + SHIFT + R` | **Restart Shell** | Restarts Quickshell and reloads Hyprland config. |
| `SUPER + C` | Terminal | Launches `kitty`. |
| `SUPER + E` | File Manager | Launches a new `nautilus` window (`nautilus --new-window`). |
| `SUPER + B` | Web Browser | Launches `ardia`. |
| `SUPER + SHIFT + F23` | Right Control | Sends `Control_R` via Hyprland `send_shortcut`. |

### Windows & Workspaces

| Keybind | Action | Description |
|---|---|---|
| `SUPER + Q` | Close Window | Closes the active window. |
| `ALT + Tab` / `ALT + SHIFT + Tab` | Switch Latest Window (MRU) | Switches to the most recently focused window across all workspaces and monitors; hold `ALT` and tap `Tab` / `SHIFT + Tab` to cycle further back in MRU order. |
| `SUPER + V` | Toggle Floating | Switches window between floating and tiled. |
| `SUPER + M` | Exit Session | Stops the UWSM session cleanly (or exits Hyprland directly). |
| `SUPER + P` | Pseudotile | Toggles pseudotiling (dwindle layout). |
| `SUPER + J` | Toggle Split | Toggles split orientation (dwindle layout). |
| `SUPER + 1 … 0` | Switch Workspace | Switches to workspace 1 through 10 (on `matenix`: monitor-aware — `1–10` on left Samsung, `11–20` on right Dell). |
| `SUPER + SHIFT + 1 … 0` | Move to Workspace | Moves the active window to workspace 1 through 10 (on `matenix`: active monitor's bank) and follows it. |
| `SUPER + ALT + 1 … 0` | Switch Other Monitor's Workspace (`matenix`) | Jumps directly to slot 1–10 on the other monitor (`11–20` from Samsung, `1–10` from Dell). |
| `SUPER + ALT + SHIFT + 1 … 0` | Move to Other Monitor's Workspace (`matenix`) | Moves the active window directly to slot 1–10 on the other monitor and follows it. |
| `SUPER + S` | Toggle Scratchpad | Shows or hides the `special:magic` scratchpad workspace. |
| `SUPER + SHIFT + S` | Move to Scratchpad | Moves the active window to `special:magic` and follows it. |
| `SUPER + Left Drag` | Move Window | Drags window with the mouse. |
| `SUPER + Right Drag` / `SUPER + CTRL + Left Drag` | Resize Window | Resizes window with the mouse. |

### Scrolling Layout (`config/hypr/conf/scrolling.lua`)

Hyprland uses the built-in `scrolling` layout by default: windows open as columns on a horizontal strip, with workspaces stacked vertically per monitor.

| Keybind / Gesture | Action | Description |
|---|---|---|
| `SUPER + F` | **Smart Width Toggle** | Toggles between `1.0` (full width) and the window's previous width (defaults to `0.5` if opened full-width; falls back to maximize when floating or in another layout). |
| `SUPER + SHIFT + F` | **True Fullscreen** | Toggles exclusive fullscreen mode. |
| `SUPER + R` / `SUPER + CTRL + R` | Cycle Widths | Cycles preset column widths (`0.333`, `0.5`, `0.667`, `1.0`) forward / backward. |
| `SUPER + ü` / `SUPER + ó` | Adjust Width (±10%) | Shrinks (`-0.1`) or expands (`+0.1`) the focused column width. |
| `SUPER + ő` / `SUPER + ú` | Consume / Expel | Pulls the previous/next window into the current column or expels it. |
| `SUPER + CTRL + C` | Center Column | Centers the focused column on screen. |
| `SUPER + ← / →` | Focus Column | Moves focus left/right across columns (and to the adjacent monitor at strip edges). |
| `SUPER + ↑ / ↓` | Focus in Column | Moves focus up/down within a stacked column. |
| `SUPER + CTRL + ← / →` | Swap Column | Swaps the focused column left/right. |
| `SUPER + CTRL + ↑ / ↓` | Move in Column | Moves the active window up/down inside its column. |
| `SUPER + Page Down / Up`<br>`SUPER + U / I` | Next / Prev Workspace | Moves to the next or previous workspace on this monitor (including empty trailing workspace). |
| `SUPER + CTRL + Page Down / Up`<br>`SUPER + CTRL + U / I` | Move to Workspace | Moves the active window to the next or previous workspace and follows it. |
| `SUPER + SHIFT + Arrows` | Focus Monitor | Moves focus to the monitor in that direction. |
| `SUPER + SHIFT + CTRL + Arrows` | Move to Monitor | Moves the active window to the monitor in that direction and follows it. |
| `SUPER + Mouse Scroll` | Scroll Columns | Focuses column left/right. |
| `SUPER + SHIFT + Mouse Scroll` | Switch Workspace | Cycles existing workspaces (`e+1` / `e-1`). |
| **3-Finger Horizontal Swipe** | Strip Scroll | Smooth 1:1 horizontal scrolling across columns (snaps to column edges). |
| **3-Finger Vertical Swipe** | Workspace Switch | Switches vertical workspaces (creates a new one past the end). |
| **4-Finger Vertical Swipe** | Live Overview | Pulls the Overview open or closed 1:1 with finger movement. |

**Automatic Column Widths**: Terminals (`kitty`, `CosmicTerm`, `foot`, `Alacritty`, `wezterm`, `gnome-console`) and file managers (`thunar`, `nautilus`, `CosmicFiles`, `dolphin`) open at `0.5` width; all other apps open at `1.0`. Self-maximize events are suppressed so apps respect column geometry.

### Screenshots, Hardware Keys & Lid Switch

| Key / Event | Action |
|---|---|
| `Print` | Open the freeze & capture overlay in **Screen** mode (`qs ipc call capture snip output`). |
| `ALT + Print` | Open the freeze & capture overlay in **Window** mode (click a window, then resize handles outward/inward or copy/save/annotate). |
| `SHIFT + Print` | Open the freeze & capture overlay in **Rectangle** mode (draw and freely resize/move selection before copying/saving/annotating). |
| `CTRL + Print` | Quick screenshot focused output straight to clipboard (`grim`). |
| `CTRL + SHIFT + Print` | Quick screenshot selected region straight to clipboard (`slurp` + `grim`). |
| `XF86AudioRaiseVolume` / `LowerVolume` | Adjusts output volume by ±5% (capped at 150%) + OSD toast. |
| `XF86AudioMute` | Toggles output mute + OSD toast. |
| `XF86AudioMicMute` | Toggles microphone mute + OSD toast. |
| `XF86AudioPlay`, `CTRL + ALT + Tab` (F11 overview key), `ALT + P` | Toggles media playback (`playerctl play-pause`). |
| `XF86AudioNext` / `Prev` | Skips track forward / backward. |
| `XF86MonBrightnessUp` / `Down` | Adjusts laptop screen brightness by ±10% (clamped to a 1% minimum) + OSD toast. |
| Laptop Lid Close | With 1 monitor: suspends system. With external monitor: disables `eDP-1`. |
| Laptop Lid Open | Re-enables `eDP-1` (`2880x1800@120`, scale 2, VRR). |

---

## 4. Top Panel & Modular Widgets

The top panel ([`Bar.qml`](file:///home/mate/dotfiles/config/quickshell/bar/Bar.qml)) hosts 22 modular widgets configurable via **Bar Settings**:

| Widget | Left Click | Right / Middle Click | Details |
|---|---|---|---|
| **Workspaces** | Focus workspace | Right/Middle: Toggle Overview. Scroll: cycle workspaces | Shows active workspaces per monitor with optically centered digits. |
| **Clipboard** | Open clipboard history | Middle: Pause/resume history | Search `cliphist` text/image entries, pin favorites (preserved across Wipe), pause history, and auto-skip password managers (Bitwarden/KeePassXC). |
| **Night Light** | Open Night Light menu | Right/Middle: Toggle on/off | Warmth slider (`2500–6000 K`, edits scheduled warmth when in Automatic mode) and automatic schedule (`20:00–08:30`) via `hyprsunset`. |
| **Caffeine** | Toggle keep-awake on/off | Right/Middle: Preset timer menu | Wayland `IdleInhibitor` with `Indefinitely`, `15m`, `30m`, `1h`, `2h`, `4h` timers and countdown. |
| **System Stats (Minimon)** | Open sensor popup | Right/Middle: Open system monitor | Live sparklines/rings/values for CPU, CPU Temp, Memory, Network, Disk, and Intel Arc GPU. |
| **Weather** | Open modular forecast | Right: Weather settings. Middle: Refresh forecast | Current summary, 12h/24h hourly timeline, configurable detail tiles, 3–10 day forecast, location search/IP auto-locate, and unit settings (HungaroMet 10-min stations + Open-Meteo hybrid, or Open-Meteo exclusively). |
| **Clock & Calendar** | Open calendar & agenda | — | Month calendar synced with Evolution Data Server (GNOME Calendar / Nextcloud / Google / Neptun) + tasks. |
| **Screen Recorder** | Stop & save recording | Right/Middle: Open Capture Studio | Shown only while recording (`REC MM:SS`); saves to `~/Videos/Recordings/`. |
| **Privacy Indicator** | Open active capture list | — | Appears when mic, webcam, or screen capture is active, with quick mute/stop actions. |
| **Removable Drives** | Open drive menu | — | Appears when USB/SD media is present; supports automount, open in Files, and safe eject (`udisksctl`). |
| **Background** | Open Background settings | Right: Next wallpaper / toggle anim pause. Middle: Pause/Resume | Switch between Folder slideshows, Single images/animations (`.png`, `.apng`, `.webp`, `.gif`), Live GPU shader scenes or Hyprland refresh-matched (up to 120+ fps) video / APNG / WebP / GIF loops, and Solid backdrops, plus snow overlay, blur, dim, and fit effects. |
| **System Tray** | Focus / activate item | Right: App context menu | Hosts StatusNotifierItem (SNI) tray icons (filters out `superwhisper-pods`, which is handled by the dedicated **AirPods** module). |
| **Display & Brightness** | Open display menu | Scroll: adjust brightness | Laptop + external DDC/CI brightness, keyboard backlight (`Off`/`Low`/`High`), `60/120 Hz` toggle, and quick capture actions. |
| **Tiling Layout** | Toggle `scrolling` ↔ `dwindle` | Right: Layout list & actions | Switch between `dwindle`, `master`, `scrolling`, and `monocle`, plus column/split actions. |
| **Media Player** | Open media popup | Right/Middle: Play/Pause | Album art, title/artist, seek bar, volume, and player switcher (MPRIS). Remote (`http(s)://`) album art is downloaded with `curl` into `~/.cache/quickshell/hcs-art/` (pruned after 7 days) and shown from disk; the shell itself never loads images over the network, because Qt 6.12's TLS code crashed Quickshell while fetching cover art. |
| **Volume** | Open audio mixer | Middle: Toggle mute. Scroll: volume | Output/input device selector, per-app PipeWire sliders, and `pavucontrol` shortcut. |
| **AirPods** | Open AirPods controls | Middle: Cycle listening mode. Scroll: Adaptive level | Shown on the bar only while AirPods are connected via Superwhisper Pods (`podsd`) and enabled in Top Bar settings; per-bud/case battery meters, listening modes (Off/Transparency/Adaptive/ANC), Adaptive noise slider, Conversation Awareness, One-Bud ANC, ear detection, and active mic indicator. Also available in Quick Settings (click to take over / disconnect, chevron for controls) and via `!airpods`. |
| **Bluetooth** | Open Bluetooth menu | Middle: Toggle Bluetooth | Paired devices (with battery % and 2-click right-click forget) plus collapsible scan list. |
| **Network & VPN** | Open network menu | — | Ethernet status, NetworkManager VPN/WireGuard manager (with inline password prompt), and Wi-Fi list. |
| **Battery** | Open battery menu | — | Charge/health status, IdeaPad conservation mode toggle (`80%` ↔ `100%` charge limit), TLP power mode selector (`Power Saver` / `Balanced` / `Performance`) with `Auto` reset pill, `60/120 Hz` toggle, and session-only blur toggle. |
| **Notifications** | Open notification center | Middle: Toggle Do Not Disturb | App-grouped expandable notification stacks, inline reply (`inline-reply`), top-center toasts with Reply / action pills, swipe-to-dismiss with countdown line, and Smart Auto-DND. |
| **Quick Settings** | Open Quick Settings | — | Equivalent to `SUPER + ,`. |
| **Power Menu** | Open power menu | — | Equivalent to `SUPER + CTRL + L` (press twice or hold to confirm Log out / Restart / Shut down). |

---

## 5. Built-In Shell Apps & Features

- **HCS Settings (`!settings`, typing `Settings` in Launcher, any bar popup gear icon, or `qs ipc call settings toggle`)**: Unified native Quickshell GUI Settings application (`HCS — Settings`) with keyboard shortcuts (`Ctrl+F` search, `Alt+←`/`→` history, `Ctrl+Tab` page step, `Escape` close) and touch-friendly controls (large hit targets, flick scrolling, collapsible narrow-width drawer). Laptop-only and hardware-dependent controls (battery, IdeaPad conservation mode, TLP power profiles, internal panel `60/120 Hz` quick toggle, built-in/keyboard backlight, touchpad settings, Wi-Fi, Howdy IR face unlock, and charger sound cues) are automatically hidden on desktops or machines lacking that hardware across Settings, Quick Settings, bar popups, Top Bar customization, and the `!` launcher. Integrates all existing customizers (**Appearance & Theme** + **Opacity**, **Background**, **Top Bar**, **Weather**) alongside full system pages:
  - **Network & VPN**: Wi-Fi scan/connect/inline PSK, Hidden SSID join, Saved Networks (auto-connect & forget), live IP/Gateway/DNS/MAC details, Ethernet, NetworkManager VPN/WireGuard, and **Tailscale** exit-node switcher.
  - **Bluetooth**: Adapter toggle & discoverable mode, paired devices (connect/trust/battery/forget), live scanner.
  - **Phone & Continuity**: KDE Connect paired phones (battery, Ring Phone, Send Clipboard, Send File, Ping, Pair/Unpair).
  - **Appearance & Theme**: a **Style** tab for everyday changes (Glass / COSMIC Dark / COSMIC Light / Custom theme cards, accent swatches, match wallpaper, tint panels with accent (panel backgrounds take a trace of the accent hue; on by default for Glass, turns off when you hand-pick a surface color), panel opacity, Sharp / Soft / Round corners, sync to apps), then Profiles, Colors, Surfaces/Opacity (with live Toast/Notification test), Shape, Typography, **Match Wallpaper Accent** (native QML `Canvas` color sampling), and **Full Desktop Theme Sync** (Hyprland borders/rounding, GTK3 & GTK4/libadwaita `gtk.css` + `settings.ini` + `gsettings` palette/fonts/accent, and Qt6/Qt5/KDE/Kvantum via `make-cosmic-shell-theme.py`).
  - **Displays & Night Light**: Interactive drag-and-snap **Monitor Arrangement** canvas with Extend/Mirror presets and 15-second auto-revert confirmation, per-monitor Resolution/Hz/Scale/VRR/Orientation, internal & DDC/CI brightness, keyboard backlight, editable Night Light schedule/temperature/gamma, and **Sunshine** headless `REMOTE` display toggle.
  - **Sound & Feedback**: PipeWire output/input selectors, over-amplification cap, per-app mixer, speaker test, and optional **UI Sound Cues** (`pw-play`).
  - **Power & Battery**: Battery health/wattage, TLP mode + Auto, **Lenovo IdeaPad Conservation Mode**, Caffeine timers, and 60/120 Hz + blur toggles.
  - **Desktop & Windowing** + **Input & Keybindings**: Hyprland layout, gaps, borders, rounding, blur, animations, touchpad/mouse tuning, multi-layout keyboard switcher (`HU`/`US`/etc. + Caps/Num Lock & layout OSD), and live searchable **Keybindings Reference** (persisted safely to `~/.local/state/quickshell/hypr-overrides.lua`).
  - **Notifications & Privacy**: DND, **Smart Auto-DND** (fullscreen apps & active screen sharing), per-app notification mutes, toast duration, and live mic/camera/screenshare audit.
  - **Weather, Date & Time**, **Apps, Autostart & Services** (desktop-style Default Applications chooser for Web Browser, PDF Viewer, File Manager, Text Editor, Image/Video/Audio, Archive Manager, and Email Client with full multi-MIME `mimeapps.list` associations, XDG autostart toggles, `systemctl --user` control + journal tail), **Lock Screen & Security** (Howdy toggle, custom avatar/greeting, Caps/Layout/Weather/Power lock widgets, `hypridle.conf` timeout summary), and **About & System** (hardware/NixOS specs, removable drives, config error check & shell tools).
- **Widget Back Navigation (`Escape` & `←`)**: Drilling down from **Quick Settings** into a bar widget or **Capture Studio**, from **Display** into **Background** or **Capture Studio**, or into sub-pages/prompts (such as **Background** effects, **System Stats** sensor views, **Weather** settings, inline **Network** password prompts, or **Power** confirmations) pushes onto the shell navigation history (`WidgetHistory.qml`). Pressing `Escape` or clicking the header `←` button steps back to the previous view/widget before closing; clicking outside or completing an action dismisses everything immediately.
- **Bar Settings** (`!bar` or `qs ipc call barsettings toggle`): Toggle any of the 22 widgets, reorder within sections (`↑` / `↓`), move between Left/Center/Right, or reset defaults (`bar-config.json`).
- **Weather Settings** (Gear icon, right-click bar widget, or `qs ipc call weather open settings`): Toggle between **HungaroMet + Open-Meteo** (10-minute Hungarian station measurements merged with Open-Meteo forecasts, falling back automatically abroad) and **Open-Meteo only**; toggle and reorder bar pills (`icon`, `temp`, `condition`, `feelsLike`, `rain`, `wind`, `humidity`, `highLow`, `location`), popup sections, and 10 detail tiles; configure IP auto-locate, Open-Meteo city search, saved locations, custom coordinates, units, and refresh interval (`weather-config.json`).
- **Opacity & Transparency** (`!opacity` or `qs ipc call opacity toggle`): Independent opacity sliders for Widgets (`70%`), Bar (`56%`), Notifications (`70%`), and OSD Toast (`70%`), with **Default**, **Frosted Glass**, **Clear**, and **Solid** presets (`opacity-config.json`, synchronized with **Theme & Profiles**).
- **Theme & Profiles** (`!theme` or `qs ipc call theme toggle`, also accessible from the header **Theme** button in **Bar Settings** and **Opacity & Transparency**): Live appearance customizer with 5 tabs (**Profiles**, **Colors**, **Surfaces**, **Shape & Bar**, **Type & Motion**) and a collapsible live preview strip. Preserves the original COSMIC Dark look as the immutable **Default** profile alongside **COSMIC Light**, **Nordic Frost**, **Catppuccin Mocha**, and **Minimal Sharp** presets, and lets you create, update, rename, duplicate, and delete custom profiles (`~/.local/state/quickshell/hcs-theme.json`, synced to the lock screen). Includes a latched HSL+A color inspector, `hyprpicker` eyedropper, auto-derived accent/background readability helpers, synchronized opacities, corner radius & bar geometry sliders, UI/monospace font browsers, and animation speed scaling.
- **App Launcher** (`SUPER + Space`):
  - Default: fuzzy app search weighted by launch frequency (`launcher-usage.json`).
  - `=expr` (or plain arithmetic, `15% of 240`, `sqrt(2)`, unit/currency conversions like `100 eur to huf`, `50 km to mi`, `32 f to c`): evaluates via `qalc`; Enter copies result.
  - `?query` (or automatic fallback when no app matches): searches the web in your default browser.
  - `>cmd`: executes a shell command (`Shift + Enter` runs it inside `kitty`).
  - `:name` (or `SUPER + .`): searches Unicode emojis; Enter copies and pastes via Hyprland `send_shortcut` (`Ctrl+Shift+V` in terminals, `Ctrl+V` elsewhere), `Shift + Enter` copies only.
  - `!name` (also `/name`, `@name`): launches Quickshell panels and tools as centered floating windows (`!bar`, `!background`, `!opacity`, `!theme`, `!overview`, `!capture`, `!record`, `!lock`, `!wallpaper`, `!colorpicker`, `!power`, etc.).
- **Capture Studio** (`SUPER + Print`): Region, window, full-screen, and color picker screenshots (`Copy`, `Save & Copy` to `~/Pictures/Screenshots/`, or `Annotate` with `satty` / `swappy` fallback, with `0s`/`3s`/`5s` delay), plus screen recording (`wf-recorder` / `wl-screenrec` to `~/Videos/Recordings/` with optional system or mic audio).
- **Lock Screen** (`SUPER + L` or idle timeout): Runs in an isolated Quickshell process (`lock.qml` via `lock.sh`). Runs password (`qs-lock`) and Howdy IR (`qs-lock-face`) PAM checks in parallel so typing a password unlocks immediately even while Howdy is scanning, automatically hides face UI when Howdy/face models are absent (or toggled off in Settings → Lock Screen), avoids pre-suspend Howdy unlocks via `lockForSleep`, shows one privacy-safe glance line under the date (weather, upcoming event *time only* without titles, unread notification *count only*), Caps Lock / keyboard layout / battery top right, pause-only media controls bottom left, and Suspend / Restart / Shut down icons bottom right (press Restart / Shut down twice).
- **Background & Wallpaper Engine** ([`BackgroundModule.qml`](file:///home/mate/dotfiles/config/quickshell/modules/BackgroundModule.qml), `!background`): Switch cleanly between **Folder** slideshows (custom/recent folders, random vs sequential, configurable interval or manual, subfolders toggle, per-monitor vs synced, virtualized thumbnail browser, Bing fetch trigger), **Single Image** (built-in folder gallery or native `zenity` file picker supporting JPG, PNG, APNG, WebP, SVG, and GIF with recent strip), **Animated** (runs automatically on AC power whenever not in **Power Saver**, or on battery when explicitly overridden via **Performance** mode — auto-switches to your fallback static mode on battery/Power Saver and restores Animated on AC/Balanced or Performance; includes 5 GPU fragment shaders synced to Hyprland's live monitor refresh rate — *Aurora Silk*, *Ambient Orbs*, *Starfield*, *Silk Waves*, *Velvet Flow* — with palettes/eyedropper/speed/intensity, or **Video / GIF / APNG** loops supporting native full-framerate & full-resolution `.mp4`/`.webm`/`.mkv`/`.mov` videos, `.apng` / animated `.png`, and animated `.webp` up to Hyprland's live refresh rate such as 120 fps when wrapped with `qt6.qtmultimedia` + `qt6.qtimageformats` per [`NIXOS_NOTES.md`](file:///home/mate/dotfiles/docs/NIXOS_NOTES.md), falling back to `ffmpeg` animated WebP at Hyprland's refresh rate or GIF capped at 50 fps otherwise; auto-pauses on fullscreen), and **Solid** backdrops (swatches, hex/`hyprpicker` eyedropper, vignette). Shared **Effects** (and the header ❄️ quick-toggle) include fit mode (`Fill`/`Fit`/`Stretch`/`Center`), crossfade speed, dim, blur, subtle Ken Burns pan/zoom, and a GPU **Snow** atmospheric overlay shader (density & fall speed, synced to Hyprland refresh rate, paused on fullscreen, and gated by the same AC/Power Saver/Performance policy), persisted in `wallpaper-config.json` and mirrored (blurred) onto the lock screen.

---

## 6. Other Dotfiles & Scripts

- **Fish Shell** ([`config/fish/`](file:///home/mate/dotfiles/config/fish)):
  - [`config.fish`](file:///home/mate/dotfiles/config/fish/config.fish): initializes `starship` and `zoxide`, suppresses greeting.
  - [`conf.d/aliases.fish`](file:///home/mate/dotfiles/config/fish/conf.d/aliases.fish): NixOS helpers (`nixupd`, `nixgb`), `rm` → `trash`, `vim` → `nvim`, and `neofetch` → `fastfetch -c ~/.config/fastfetch/custom.jsonc`.
  - [`conf.d/functions.fish`](file:///home/mate/dotfiles/config/fish/conf.d/functions.fish): `nixrbd` (NixOS rebuild; auto-adds `--specialisation eac` when booted into the `*-cachyos-eac*` kernel), `vpn` (Tailscale exit-node toggle), `pm` (ACPI `platform_profile`), `cm` (Lenovo IdeaPad conservation mode), `tb` (`termbin.com` pastebin), `nixify` (exports `NIX_LD` / `NIX_LD_LIBRARY_PATH`), `screenoff`, `myip`, `bat`, `vencord`.
- **Kitty** ([`config/kitty/kitty.conf`](file:///home/mate/dotfiles/config/kitty/kitty.conf)): JetBrains Mono Nerd Font Mono, `0.7` background opacity, beam cursor, no decorations, `fish` shell.
- **Neovim** ([`config/nvim/`](file:///home/mate/dotfiles/config/nvim)): Lazy.nvim plugin setup.
- **Qt & KDE Theme Generator** ([`config/qt6ct/make-cosmic-shell-theme.py`](file:///home/mate/dotfiles/config/qt6ct/make-cosmic-shell-theme.py)): Generates matching `CosmicShell` palettes, fonts, and `Pop` icon settings for `qt6ct`, `qt5ct`, KDE (`kdeglobals` + color scheme), and `Kvantum` (`KvArcDark` or `KvArc` recolored to match `Theme.qml` or `~/.local/state/quickshell/hcs-theme.json`). The generated `CosmicShell` files are git-ignored; ThemeSync regenerates them whenever the theme changes (or run `qs ipc call themesync syncQt`).
- **Utility Scripts** ([`scripts/`](file:///home/mate/dotfiles/scripts), linked to `~/.scripts/`):
  - [`tlpmodes.sh`](file:///home/mate/dotfiles/scripts/tlpmodes.sh): switches or cycles `low-power` / `balanced` / `performance` (used by Quickshell's `PowerProfile`).
  - [`bingpaper.sh`](file:///home/mate/dotfiles/scripts/bingpaper.sh): downloads today's 4K Bing wallpaper into `~/Pictures/BingWallpaper`.
  - [`sunshine.sh`](file:///home/mate/dotfiles/scripts/sunshine.sh): Sunshine virtual monitor (prep-cmd of the Sunshine apps in `~/.config/sunshine/apps.json`). `start` creates a headless `REMOTE` Hyprland output at the Moonlight client's resolution/FPS right of the rightmost active physical monitor and holds a systemd `idle:sleep:handle-lid-switch` inhibitor; `stop` re-enables `eDP-1` (when present), removes `REMOTE`, and releases the inhibitor; `vnc` is `start` without the inhibitor (used by the Settings toggle). On laptops, while `REMOTE` exists, closing the lid only disables `eDP-1` instead of suspending.
    - Usage: run `sunshine` in a terminal inside Hyprland (no systemd service; config in `~/.config/sunshine/`), pair Moonlight via `https://localhost:47990`, connect to `<hostname>.local`/LAN IP or the Tailscale IP, and launch **Desktop**.

---

## 7. Key Configuration Files

| Path | Purpose |
|---|---|
| [`config/hypr/hyprland.lua`](file:///home/mate/dotfiles/config/hypr/hyprland.lua) | Compositor entry point: monitors, touchpad device, and submodule imports. |
| [`config/hypr/conf/scrolling.lua`](file:///home/mate/dotfiles/config/hypr/conf/scrolling.lua) | Scrolling layout settings, column width rules, touchpad gestures, and `SUPER+F` toggle. |
| [`config/hypr/conf/keybinds.lua`](file:///home/mate/dotfiles/config/hypr/conf/keybinds.lua) | Input settings, core/IPC shortcuts, screenshots, media keys, and lid switch hooks. |
| [`config/hypr/conf/rules.lua`](file:///home/mate/dotfiles/config/hypr/conf/rules.lua) | Floating/centering rules, dynamic browser PiP/extension placement, and Quickshell blur rules. |
| [`config/hypr/conf/autostart.lua`](file:///home/mate/dotfiles/config/hypr/conf/autostart.lua) | Startup services (`qs`, `cliphist`, `kdeconnect-indicator`, `hyprsunset`). |
| [`config/hypr/conf/looks.lua`](file:///home/mate/dotfiles/config/hypr/conf/looks.lua) | Borders, gaps, rounding, blur, shadows, animations, and `allow_session_lock_restore`. |
| [`config/hypr/conf/environment.lua`](file:///home/mate/dotfiles/config/hypr/conf/environment.lua) | Wayland environment variables (`TZDIR`, `BROWSER`, `QS_ICON_THEME`, cursor themes). |
| [`config/hypr/hypridle.conf`](file:///home/mate/dotfiles/config/hypr/hypridle.conf) | Idle lock (`245s`), DPMS off (`250s`), suspend (`600s`), sleep hooks, and cursor re-assert. |
| [`config/hypr/scripts/lock.sh`](file:///home/mate/dotfiles/config/hypr/scripts/lock.sh) | Manages the `hcs-lock.service` Quickshell lock instance (`lock` / `sleep` / `wake`). |
| [`config/hypr/scripts/reassert-cursor.sh`](file:///home/mate/dotfiles/config/hypr/scripts/reassert-cursor.sh) | Re-applies cursor theme on DPMS/sleep wake so hardware cursors reappear immediately. |
| [`config/quickshell/shell.qml`](file:///home/mate/dotfiles/config/quickshell/shell.qml) | Main Quickshell entry point (bar, wallpaper, launcher, overview, OSDs, notifications, polkit). |
| [`config/quickshell/lock.qml`](file:///home/mate/dotfiles/config/quickshell/lock.qml) | Lock screen Quickshell entry point. |
| [`config/quickshell/Config.qml`](file:///home/mate/dotfiles/config/quickshell/Config.qml) | User-tunable initial shell defaults (clock format, calendar options, default weather location, wallpaper directory). |
| [`config/quickshell/Theme.qml`](file:///home/mate/dotfiles/config/quickshell/Theme.qml) | Single source of truth for COSMIC Dark colors, spacing, radii, fonts, and default opacities. |
