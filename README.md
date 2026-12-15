# NotchIsland

A **~265 KB** pure-native **Swift 6 + SwiftUI + AppKit** Liquid Glass Dynamic Island for macOS — zero Electron, zero third-party dependencies, privacy-first, built for **macOS 14 / 15 / 26** and the **AI coding workflow**.

[![macOS 14+](https://img.shields.io/badge/macOS-14%20%7C%2015%20%7C%2026-black?logo=apple)](https://github.com/zh-mingyu/NotchIsland/releases)
[![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](https://github.com/zh-mingyu/NotchIsland)
[![Size](https://img.shields.io/badge/Size-~265KB-34C759)](https://github.com/zh-mingyu/NotchIsland/releases)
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

## ✨ Highlights

* **🍎 Native Liquid Glass (macOS 26) & Full macOS 14–15 Support**: Uses native `.glassEffect(.regular)` on macOS 26 Tahoe and gracefully adapts to system frosted glass on macOS 14 / 15. Works seamlessly on both MacBook notched displays and external flat monitors.
* **⚡ Live AI Agent Monitor**: Lightweight, read-only local monitoring for active **Antigravity**, **Claude Code / Desktop**, **Codex**, and **DeepSeek Harness (DSH)** sessions. Hover any active session to pop out a floating Liquid Glass card on the left showing its latest Chain-of-Thought (CoT) reasoning and recent tool actions.
* **🔒 Privacy-First Collapsed State**: Never leaks task names or sensitive text when collapsed — only a whisper-thin `40 × 3.5 pt` status indicator sits cleanly beneath the menu bar.
* **📦 File Drop Shelf (5-Column Grid)**: Drag any files, images, or PDFs to the top center to stash them. Renders crisp 2× Retina thumbnails for images and PDFs, supports vertical scroll, drag-out to any app, and right-click path copy.
* **📋 Multimodal Clipboard History**: Automatically captures copied text, links, RTF, images, and Finder files (`⌘+C` or right-click Copy) for one-click re-copy.
* **🖼️ Floating Hover Preview**: Hover any image in the Shelf or Clipboard to view a crisp, non-intrusive Liquid Glass preview on the left.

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
