# NotchIsland

一个纯原生 **Swift 6 + SwiftUI + AppKit** 打造的 **macOS 26 液态玻璃（Liquid Glass）灵动岛** 轻量效率工具（仅 ~240 KB，无 Electron，零后台负担）。

## ✨ 核心特性

* **🍎 原生 macOS 26 液态玻璃 & Q 弹物理动效**：直接调用 macOS 26 `.glassEffect(.regular)` 与 CoreAnimation GPU 弹簧动画，支持 MacBook 刘海屏无缝贴合 & 外接大显示器隐身自适应。
* **🔒 隐私优先**：收起时彻底隐藏所有任务名称与文字，仅在顶部菜单栏下方保留极细状态光条，旁人路过或投屏不泄露隐私。
* **📦 文件暂存篮（5 列网格）**：拖入任意文件/图片/PDF 暂存，自动生成 2× Retina 原图与 PDF 首页缩略图，支持直接拖出到任意窗口、右键复制路径。
* **📋 剪贴板历史**：自动记录文字、链接、富文本、复制的图片与访达文件，一键点击复贴。
* **🖼️ 左侧液态玻璃大图/详情浮窗**：鼠标悬停在图片或活跃任务上时，左侧 Q 弹浮出高清大图或实时思考详情卡。
* **⚡ Antigravity 实时任务监控**：低开销只读监听本机 Antigravity 活跃窗口，实时显示运行/后台状态、最近执行动作与思考过程（未安装 Antigravity 时暂存篮与剪贴板照常独立使用）。

## 🖥️ 环境要求

* Apple Silicon Mac（M1 / M2 / M3 / M4）
* macOS 26.0 及以上（使用原生 `.glassEffect()` API）
* Xcode Command Line Tools（用于源码编译）

## 🚀 快速开始

### 从源码编译运行（推荐，2 秒完成，无 Gatekeeper 拦截）
```bash
git clone https://github.com/zh-mingyu/NotchIsland.git
cd NotchIsland
chmod +x build_and_run.sh
./build_and_run.sh
```

### 直接下载 Release 中的 `NotchIsland.zip`
1. 解压并将 `NotchIsland.app` 拖入「应用程序」文件夹；
2. 如首次打开提示“无法验证开发者/已损坏”，在终端执行：
   ```bash
   xattr -cr /Applications/NotchIsland.app && open /Applications/NotchIsland.app
   ```
