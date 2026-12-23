# NotchIsland

**Stop `Cmd+Tab`-ing across AI coding sessions just to see if they're done.**

A **< 1 MB** pure-native **Swift 6 + SwiftUI + AppKit** Liquid Glass Dynamic Island, Spatial Workrooms, Native Calendar, Network Monitor, Radial Pie Menu & Touch ID Privacy Veil for macOS — zero Electron, zero third-party dependencies, privacy-first, built for **macOS 14 / 15 / 26**.

[![macOS 14+](https://img.shields.io/badge/macOS-14%20%7C%2015%20%7C%2026-black?logo=apple)](https://github.com/zh-mingyu/NotchIsland/releases)
[![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](https://github.com/zh-mingyu/NotchIsland)
[![Size](https://img.shields.io/badge/Size-~830KB-34C759)](https://github.com/zh-mingyu/NotchIsland/releases)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

<p align="center">
  <img src="assets/preview-live.jpg" alt="NotchIsland Live AI Agent Monitor" width="100%" />
</p>

<table>
  <tr>
    <td align="center" width="50%">
      <img src="assets/preview-shelf.jpg" alt="NotchIsland File Shelf" width="100%" /><br/>
      <sub><b>File Shelf</b> · 2× Retina Thumbnails & Hover Preview</sub>
    </td>
    <td align="center" width="50%">
      <img src="assets/preview-clipboard.jpg" alt="NotchIsland Clipboard History" width="100%" /><br/>
      <sub><b>Clipboard</b> · Text, Links, Images & Files</sub>
    </td>
  </tr>
</table>

## 💡 Why NotchIsland?

If you work with multiple AI agents on Mac (**Antigravity**, **Claude Code / Desktop**, **Codex**, **DeepSeek Harness**), you probably know these four daily paper cuts:

1. **Endless `Cmd+Tab`-ing** just to check which agent finished, which one got stuck, and what it's currently thinking.
2. **Menu bar clutter & awkward external monitors**: juggling separate tools for a file shelf, clipboard history, and task monitoring — while most notch utilities feel out of place on flat external displays.
3. **Privacy leaks**: always-on HUDs or desktop pets expose your private project names the second someone walks behind you or you share your screen.
4. **Clunky cross-window file & image transfers**: dragging files across spaces or finding an image you copied 3 minutes ago takes way too many clicks.

**NotchIsland solves all of this — plus Spatial AI Workrooms, a Native Full-Month/Week Calendar, Live Network Speed & Latency Monitor, Radial Pie Menu, and Touch ID Privacy Veil — in one < 1 MB native Swift app.**

## ✨ Highlights (6-Tab Liquid Glass Island)

* **🔒 Invisible & Privacy-First When Idle**: Collapses to a whisper-thin `40 × 3.5 pt` status hairline beneath the menu bar — zero text leaked during screen sharing.
* **🍎 Native Liquid Glass (macOS 26) & macOS 14–15 Support**: Uses native `.glassEffect(.regular)` on macOS 26 Tahoe and 120Hz hardware frosted glass on macOS 14 / 15. Looks seamless on both notched MacBooks and external monitors.
* **📦 `Shelf` — File Drop, `⌘V` Clipboard Stash & Predictive Smart Folders**:
  * Drag any files, images, or PDFs to the top center — or hit **`⌘V`** / click **Paste** to stash copied files, screenshots (auto-saved as PNG), or text snippets directly onto the Shelf. Renders 2× Retina thumbnails, hover previews, drag-out to any app, and right-click path copy.
  * **✨ Predictive Smart Folders (`猜你想点`)**: A 6-signal local ranking engine (recency, Frecency, frontmost app affinity, active AI workspace boost, Spotlight usage & SQLite click learning) that predicts the folders you're most likely to open next in a serene 4×3 Finder glass grid.
* **⚡ `Live` — AI Agent Monitor**: Lightweight, read-only local monitoring for active **Antigravity**, **Claude Code / Desktop**, **Codex**, and **DeepSeek Harness (DSH)** sessions. Hover any active session to pop out a floating Liquid Glass card on the left showing its latest Chain-of-Thought (CoT) reasoning and recent tool actions.
* **🏢 `Rooms` — Spatial AI Workrooms**: Let every AI coding workspace build its own interactive HTML/Canvas workroom (`.deskpet/scene.json` + `.deskpet/scene.html`) with one-click **Copy Builder Prompt**. Features automatic workspace pulse (`floor.pulse` recent files & git commits + optional `.deskpet/probe.py` live telemetry), 120Hz notch-to-stage morphing, automatic `scene.html` hot-reload, and one-click **Refresh All**.
* **📅 `Cal` — Native Liquid Glass Calendar & Things 3 Agenda**:
  * **Compact Island Split View**: Mini-month with color dots on the left, rolling-digit selected-day agenda + upcoming DDL countdowns + inline quick-add on the right.
  * **120Hz Expanded Month & Week Stage**: Pre-warmed notch morph into a luminous translucent Liquid Glass hairline grid with **Month / Week** toggle, Apple Watch-style rolling `.numericText` date headers, daily completion ring, **in-place Things 3 accordion editing** (zero-teardown 120Hz unfold), **tactile drag-and-drop rescheduling** (custom floating capsule preview, `⌥`-drag duplication & trackpad haptics), and right-click instant color switching.
* **🚀 Native Launch at Login**: Built-in **Launch at Login (`开机自动启动`)** menu bar toggle powered by macOS `SMAppService.mainApp` (with graceful `LaunchAgents` fallback).
* **🌐 `Net` — Live Network Speed & Multi-Site Latency**:
  * Real-time macOS interface throughput (`↓ / ↑` via native `getifaddrs`, zero subprocesses).
  * One-click **Cloudflare 10MB download speed test** with live `Mbps` readout and progress bar.
  * Concurrent HTTP/TLS roundtrip latency matrix for domestic, global, and AI/dev sites (Google, GitHub, ChatGPT, Claude, Gemini, YouTube, Baidu, Bilibili, Taobao) — supports adding custom URLs, single-site re-probe, and color-coded latency badges.
* **📋 `Clip` — Multimodal Clipboard History**: Automatically captures copied text, links, RTF, images, and Finder files (`⌘+C` or right-click Copy) for one-click re-copy and floating hover image previews.

## 🎯 Cursor-Centered Radial Pie Menu & Touch ID Privacy Veil

Hold **Right `⌘`** (`0.14s`) or **Middle / Side Mouse Button** anywhere on screen to bloom a double-layered Liquid Glass wheel directly under your cursor. Flick your wrist toward any slice (`Antigravity`, `Terminal`, `Sleep`, `Lock Mac`, `Mute`, `Downloads`) and release to execute — with crisp trackpad haptic ticks, infinite-distance flick tracking, and a toggle in the menu bar.

* **🛡️ Touch ID Liquid Glass Privacy Veil (`Lock Mac` slice or `⌃⌥Space`)**: Sweeps two GPU-composited **120Hz ProMotion** Liquid Glass curtains smoothly inward from both sides across every connected display, floats an Apple StandBy-style dynamic rolling clock, snaps the lock badge shut with haptic feedback, keeps your Mac display awake via native `IOKit` power assertions, offers 3 ambient styles (`Frost`, `Obsidian`, `Aurora`), and requires **Touch ID or your Mac password** (woken by any click or keypress) to part the curtains open again.

<table>
  <tr>
    <td align="center" width="50%">
      <img src="assets/preview-pie.jpg" alt="NotchIsland Liquid Glass Radial Pie Menu" width="100%" /><br/>
      <sub><b>Radial Pie Menu</b> · Hold Right ⌘ or Middle Click & Flick</sub>
    </td>
    <td align="center" width="50%">
      <img src="assets/preview-veil.jpg" alt="NotchIsland Touch ID Liquid Glass Privacy Veil" width="100%" /><br/>
      <sub><b>Touch ID Privacy Veil</b> · 120Hz Side-Closing Glass Curtain & Keep-Awake Clock</sub>
    </td>
  </tr>
</table>

## 🖥️ Requirements

* Apple Silicon Mac (M1 / M2 / M3 / M4)
* **macOS 14.0 or later** (native Liquid Glass on macOS 26+, adaptive frosted glass on macOS 14 / 15)

## 🚀 Installation

### Option 1: Download Prebuilt App (Recommended)
1. Download `NotchIsland.zip` from [Releases](https://github.com/zh-mingyu/NotchIsland/releases).
2. Unzip and drag `NotchIsland.app` into `/Applications`.
3. Since this is an unsigned indie build, if macOS Gatekeeper warns on first launch, run this once in Terminal:
   ```bash
   xattr -cr /Applications/NotchIsland.app && open /Applications/NotchIsland.app
   ```

### Option 2: Build from Source (2 seconds, no Gatekeeper prompt)
```bash
git clone https://github.com/zh-mingyu/NotchIsland.git
cd NotchIsland
chmod +x build_and_run.sh
./build_and_run.sh
```

## 📄 License

[MIT](LICENSE)
