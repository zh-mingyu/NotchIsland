<div align="center">

# Notch My Problem

### Stop `Cmd+Tab`-ing across AI coding sessions. Drop it in the notch — *it's Notch My Problem.*

<sub>Formerly <i>NotchIsland</i> · A **`~1 MB` download (`~5 MB` native app · `~1%` idle CPU)** pure **Swift 6 + SwiftUI + AppKit** Liquid Glass command hub for macOS — AI Agent Monitor, Spatial Workrooms, 120Hz Native Calendar, Prompt Vault, Predictive Smart Folders, Network Monitor, Radial Pie Menu & Touch ID Privacy Veil. **Zero Electron, zero third-party dependencies, 100% free & open source.**</sub>

[![GitHub Stars](https://img.shields.io/github/stars/zh-mingyu/NotchIsland?style=flat&logo=github&color=f59e0b)](https://github.com/zh-mingyu/NotchIsland/stargazers)
[![Latest Release](https://img.shields.io/github/v/release/zh-mingyu/NotchIsland?style=flat&color=007AFF)](https://github.com/zh-mingyu/NotchIsland/releases)
[![macOS 14+](https://img.shields.io/badge/macOS-14%20%7C%2015%20%7C%2026-black?logo=apple)](https://github.com/zh-mingyu/NotchIsland/releases)
[![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](https://github.com/zh-mingyu/NotchIsland)
[![Footprint](https://img.shields.io/badge/Size-~1%20MB%20zip%20%C2%B7%20~1%25%20idle%20CPU-34C759)](https://github.com/zh-mingyu/NotchIsland/releases)
[![Dependencies](https://img.shields.io/badge/Dependencies-0-10B981)](https://github.com/zh-mingyu/NotchIsland)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

[**⬇️ Download Latest Release (`NotchIsland.zip`)**](https://github.com/zh-mingyu/NotchIsland/releases/latest) · [**⚡ Build from Source**](#option-2-build-from-source-zero-gatekeeper-prompt) · [**⭐ Star on GitHub**](https://github.com/zh-mingyu/NotchIsland/stargazers)

> ⭐ **Digging the name — or the `~1 MB` zero-Electron speed?** If you clone or download **Notch My Problem** and it saves you from `Cmd+Tab` hell, drop a **Star** at the top-right — it's free, takes 0.5 seconds, and keeps this indie Mac project alive!

</div>

<p align="center">
  <img src="assets/preview-live.jpg" alt="NotchIsland Live AI Agent Monitor" width="100%" />
</p>

<table>
  <tr>
    <td align="center" width="50%">
      <img src="assets/preview-shelf.jpg" alt="NotchIsland File Shelf" width="100%" /><br/>
      <sub><b>File Shelf</b> · 2× Retina Thumbnails, <code>⌘V</code> Paste &amp; Predictive Smart Folders</sub>
    </td>
    <td align="center" width="50%">
      <img src="assets/preview-clipboard.jpg" alt="NotchIsland Clipboard History" width="100%" /><br/>
      <sub><b>Clipboard</b> · Text, Links, Images &amp; Finder Files</sub>
    </td>
  </tr>
</table>

---

## Why Notch My Problem?

If you juggle multiple AI coding agents on Mac (**Antigravity**, **Claude Code / Desktop**, **Codex**, **DeepSeek Harness**), you probably hit the same four daily paper cuts:

1. **Endless `Cmd+Tab`-ing** just to check which agent finished, which one got stuck, and what it's currently thinking.
2. **Menu bar bloat & awkward external monitors** — running five separate utilities for a file shelf, clipboard history, calendar, and network speed, while most notch apps look broken on flat external displays.
3. **Privacy leaks during screen sharing** — always-on HUDs or desktop pets expose private project names the second someone walks behind you.
4. **Clunky cross-window transfers** — dragging files across spaces or pulling back an image you copied 3 minutes ago takes way too many clicks.

| | |
| :--- | :--- |
| **Footprint** | **`~1 MB` zip · `~5 MB` native Swift 6 binary** (zero third-party dependencies) |
| **Idle Efficiency** | **`~1%` idle CPU** on Apple Silicon — pure native AppKit/SwiftUI, zero Electron background burn |
| **Idle Privacy** | Collapses into a whisper-thin `40 × 3.5 pt` status hairline — zero leaked titles |
| **Native Motion** | Native macOS 26 `.glassEffect` Liquid Glass, unified 120Hz notch-retraction glass dissolve & hardware-isolated drag physics |
| **All-in-One** | 7-Tab Island (`Shelf`, `Live`, `Rooms`, `Cal`, `Net`, `Clip`, `Prompt`) + Smart Folders + Radial Pie Menu + Touch ID Privacy Veil |
| **License** | 100% Free & Open Source ([MIT](LICENSE)) |

---

## Engineered for Locked 120Hz (Not Another Wrapper)

Most floating macOS utilities drop frames the second you drag a card or type into a frosted glass window. **Notch My Problem** sweats the AppKit / Core Animation internals so every interaction feels like first-party Apple software:

* **WindowServer-Level 120Hz Dragging** — Dragging a calendar task lifts a dedicated, pre-warmed `240 × 82` floating `NSPanel` moved directly via hardware `setFrameOrigin` (`0` main-window redraws per pixel moved, live target-date badge, `⌥`-drag duplication, and smooth spring snap-back).
* **Zero-Reflow Editing & Native AppKit Input** — The calendar composer wraps a direct AppKit `NSTextField` (`0` SwiftUI layout transactions per keystroke, native Chinese/CJK IME), backed by **SQLite WAL** single-pass writes and a docked zero-reflow quick editor so `NSScrollView` never stutters.
* **Unified Liquid Glass Retraction** — Every expanded stage (`Cal`, `Rooms`, `Prompt`, `Smart Folders`) pre-warms its GPU backing store silently at launch, springs out from the notch with 0.7× elastic return morphing, and dissolves smoothly back into the notch via window-level `NSAnimationContext` vibrancy fades.

---

## Highlights (7-Tab Liquid Glass Island)

* **🔒 Invisible & Privacy-First When Idle** — Collapses to a whisper-thin `40 × 3.5 pt` status hairline beneath the menu bar. Zero titles leaked during screen sharing; looks equally native on notched MacBooks and external monitors.
* **📦 `Shelf` — File Drop, `⌘V` Stash & Predictive Smart Folders**
  * Drag any files, images, or PDFs to the top center — or hit **`⌘V`** / click **Paste** to stash copied files, screenshots (auto-saved as PNG), or text snippets directly onto the Shelf. Renders 2× Retina thumbnails, hover previews, drag-out to any app, and right-click path copy.
  * **✨ Predictive Smart Folders (`猜你想点`)** — A 6-signal local ranking engine (recency, Frecency, frontmost app affinity, active AI workspace boost, Spotlight usage & SQLite click learning) that predicts the folders you're most likely to open next in a serene 4×3 Finder glass grid.
* **⚡ `Live` — AI Agent Monitor** — Lightweight, read-only local monitoring for active **Antigravity**, **Claude Code / Desktop**, **Codex**, and **DeepSeek Harness (DSH)** sessions. Hover any active session to pop out a floating Liquid Glass card showing its latest Chain-of-Thought (CoT) reasoning and recent tool actions.
* **🏢 `Rooms` — Spatial AI Workrooms** — Let every AI coding workspace build its own interactive HTML/Canvas workroom (`.deskpet/scene.json` + `.deskpet/scene.html`) with one-click **Copy Builder Prompt**. Includes automatic workspace pulse (`floor.pulse` recent files & git commits + optional `.deskpet/probe.py` live telemetry), 120Hz notch-to-stage morphing, `scene.html` hot-reload, and one-click **Refresh All**.
* **📅 `Cal` — 120Hz Native Liquid Glass Calendar & Agenda**
  * **Compact Island Split View** — Mini-month with color dots on the left, rolling-digit selected-day agenda + upcoming DDL countdowns + inline quick-add on the right.
  * **120Hz Expanded Month & Week Stage** — Pre-warmed notch morph into a luminous translucent hairline calendar with **Month / Week** toggle, Apple Watch-style rolling `.numericText` date headers, daily completion ring, **zero-reflow docked Quick Editor**, **native AppKit `NSTextField` composer** with SQLite WAL instant writes & single-row glide-up animations, and **hardware-isolated 120Hz drag-and-drop** (drag tasks across Month cells, Week columns, or straight from the right agenda list onto any date — hold `⌥ Option` to duplicate with live destination badge & trackpad haptics).
* **🌐 `Net` — Live Network Speed & Multi-Site Latency** — Native `getifaddrs` live `↓ / ↑` throughput (zero subprocesses), one-click **Cloudflare 10 MB download speed test**, and a concurrent HTTP/TLS latency matrix for dev/AI/global sites with custom URL support.
* **📋 `Clip` — Multimodal Clipboard History** — Automatically captures copied text, links, RTF, images, and Finder files for one-click re-copy, floating hover image previews, and right-click **Save as Prompt**.
* **💬 `Prompt` — Dedicated Prompt Vault** — Save and organize your frequently used AI prompts right inside the notch. Press **`⌘V`** anywhere in the tab to save from clipboard, click the top-right copy icon on any card to copy instantly, or click the card itself to morph into a 120Hz Liquid Glass Apple Notes-style search & edit workspace.

---

## Cursor-Centered Radial Pie Menu & Touch ID Privacy Veil

Hold **Right `⌘`** (`0.14s`) or **Middle / Side Mouse Button** anywhere on screen to bloom a double-layered Liquid Glass wheel right under your cursor. Flick toward any slice (`Antigravity`, `Terminal`, `Sleep`, `Lock Mac`, `Mute`, `Downloads`) and release to execute — with crisp trackpad haptic ticks and infinite-distance flick tracking.

* **🛡️ Touch ID Liquid Glass Privacy Veil (`Lock Mac` slice or `⌃⌥Space`)** — Sweeps two GPU-composited **120Hz ProMotion** Liquid Glass curtains smoothly inward across every connected display, floats an Apple StandBy-style dynamic rolling clock, snaps the lock badge shut with haptic feedback, keeps your Mac awake via native `IOKit` power assertions, offers 3 ambient styles (`Frost`, `Obsidian`, `Aurora`), and requires **Touch ID or your Mac password** to unveil.

<table>
  <tr>
    <td align="center" width="50%">
      <img src="assets/preview-pie.jpg" alt="NotchIsland Liquid Glass Radial Pie Menu" width="100%" /><br/>
      <sub><b>Radial Pie Menu</b> · Hold Right ⌘ or Middle Click &amp; Flick</sub>
    </td>
    <td align="center" width="50%">
      <img src="assets/preview-veil.jpg" alt="NotchIsland Touch ID Liquid Glass Privacy Veil" width="100%" /><br/>
      <sub><b>Touch ID Privacy Veil</b> · 120Hz Side-Closing Glass Curtain &amp; Keep-Awake Clock</sub>
    </td>
  </tr>
</table>

---

## Shortcuts & Triggers

| Trigger | Action |
| :--- | :--- |
| **Hover top-center** | Bloom **Notch My Problem** open (or drag files directly onto top-center to stash) |
| **`⌘V` (in Shelf / Prompt)** | Stash copied files/screenshots/text onto Shelf, or save clipboard text directly into Prompt Vault |
| **Drag / `⌥` + Drag (in Cal)** | Reschedule a task to another day / hold `⌥ Option` to duplicate |
| **Hold Right `⌘` (`0.14s`) / Middle Click** | Open cursor-centered Liquid Glass Radial Pie Menu |
| **`⌃⌥Space`** | Trigger Touch ID Liquid Glass Privacy Veil across all displays |
| **Menu Bar → `Launch at Login`** | Native macOS `SMAppService` Launch at Login toggle |

---

## Requirements

* Apple Silicon Mac (**M1 / M2 / M3 / M4**)
* **macOS 14.0 or later** (native `.glassEffect` Liquid Glass on macOS 26 Tahoe, adaptive hardware frosted glass on macOS 14 / 15)

## Installation

### Option 1: Download Prebuilt App (Recommended · `~1 MB`)
1. Download `NotchIsland.zip` from [GitHub Releases](https://github.com/zh-mingyu/NotchIsland/releases).
2. Unzip and drag `NotchIsland.app` into `/Applications`.
3. Since this is an unsigned indie build, if macOS Gatekeeper warns on first launch, run once in Terminal:
   ```bash
   xattr -cr /Applications/NotchIsland.app && open /Applications/NotchIsland.app
   ```

### Option 2: Build from Source (zero Gatekeeper prompt)
```bash
git clone https://github.com/zh-mingyu/NotchIsland.git
cd NotchIsland
chmod +x build_and_run.sh
./build_and_run.sh
```

---

## ⭐ Support This Indie Project

Building a pure-Swift, zero-Electron, 120Hz native macOS utility takes a lot of late-night pixel-pushing.

If you cloned **Notch My Problem** and it feels good on your Mac:
- **Drop a ⭐ Star** at the top-right — it helps other macOS & AI-coding folks discover the project!
- Found a bug or have a cool idea? Open an [Issue](https://github.com/zh-mingyu/NotchIsland/issues) — I read every single one.

## License

[MIT](LICENSE)
