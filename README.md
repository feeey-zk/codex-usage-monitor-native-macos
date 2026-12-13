# Codex Usage Monitor · Native macOS

A native macOS monitor for Codex usage, inspired by Apple’s Batteries widget. Four rings show your remaining quota, output speed, time until reset, and the next reset credit to expire.

**Apple 原生风格的 Codex 用量监视器**。像查看电池电量一样，在 Mac 桌面查看剩余额度、输出速率、重置倒计时和重置卡有效期。

[English](#english) · [中文](#中文) · [Download v1.4 for Apple silicon / 下载 1.4](https://github.com/feeey-zk/codex-usage-monitor-native-macos/releases/download/v1.4/CodexGlass-1.4-macOS-arm64.zip) · [Release notes & SHA-256](https://github.com/feeey-zk/codex-usage-monitor-native-macos/releases/tag/v1.4)

<p>
  <img src="docs/compact.png" width="180" alt="Compact layout in light mode / 浅色方形布局">
  &nbsp;&nbsp;
  <img src="docs/horizontal.png" width="330" alt="Horizontal layout in dark mode / 深色横排布局">
</p>

<sub>Previews use sample data. · 预览使用模拟数据。</sub>

## English

### Install and use

**Requirements** are an Apple silicon Mac running macOS 26 or later and a signed-in Codex account. The app looks for the CLI bundled with ChatGPT or Codex, then checks common Homebrew and local installation paths.

1. [Download v1.4](https://github.com/feeey-zk/codex-usage-monitor-native-macos/releases/tag/v1.4), unzip it, and drag **Codex Glass.app** into Applications. Open the app.
2. Drag the widget into place. Click the percentage in the menu bar or right-click the widget to see full dates, switch between quota windows when available, or hide the widget.
3. Select **横排显示** for a single row. Under **外观**, choose a solid desktop style or Liquid Glass, then select light, dark, or the system color scheme.

The v1.4 interface is in Simplified Chinese. The download is ad hoc signed and has not been notarized by Apple. If macOS blocks it, you can review the code and [build locally](#build-from-source).

### Read the four rings

| Icon | Reading | Ring progress |
| --- | --- | --- |
| Terminal | Quota left in the selected window | Fraction of quota remaining |
| Waveform | Average output on this Mac over the last 60 seconds, in tok/s | Current average relative to the highest 60-second average since launch |
| Timer | Time until the next automatic reset | Fraction of the quota window remaining |
| Ticket | Available credit count inside the icon and the next expiry below it | Fraction of the earliest-expiring credit’s lifetime remaining |

The ticket turns orange within 24 hours of expiry. Hover over a ring for details. Dates use your Mac’s local time zone. A yellow exclamation mark means the last sync failed. The app keeps the last successful reading and retries in about a minute. A dash means data is unavailable.

### Desktop behavior

Built with SwiftUI and AppKit, the app opens a standalone desktop window. No setup in the macOS widget gallery is needed. Other windows can cover it. The widget hides during Mission Control and returns to its previous position afterward, unless you hid it manually. Login launch is off by default.

To detect Mission Control, the app checks the owning process, layer, and dimensions of system windows. It does not capture screen images or collect window titles. This behavior was tested on macOS 27.2.1 and may vary on other releases.

### Data and privacy

- **Account limits** come from the local Codex CLI’s [App Server](https://learn.chatgpt.com/docs/app-server). The app only initializes the connection and calls `account/rateLimits/read`. It normally checks every five minutes, with additional checks on quota reset, credit expiry, or system wake. It never redeems credits, sends model requests, or asks for an API key.
- **Output speed** is sampled every two seconds. The rolling 60-second average includes reasoning tokens and concurrent sessions on this Mac. Codex logs usage in batches, so updates can lag. Account limits can reflect activity on other devices.
- **Local logs** are read incrementally from up to 16 recently active JSONL files in `~/.codex/sessions`. Each poll reads up to roughly 2 MiB per file and accepts usage events up to 64 KiB each. Heavy concurrency or rapid log growth can cause undercounting. The app does not upload conversations or store raw responses or credentials.
- **Background activity** pauses for log sampling and Mission Control detection when the widget is hidden. The menu bar still updates the quota. Polling pauses while the display sleeps.

### Build from source

Use an Apple silicon Mac with Swift and the macOS 26 SDK or later. No third-party Swift dependencies are required.

```sh
git clone https://github.com/feeey-zk/codex-usage-monitor-native-macos.git
cd codex-usage-monitor-native-macos
./test.sh
./build.sh "$HOME/Applications/Codex Glass.app"
```

Choose a destination that does not already exist. Omit the path to build in a temporary directory and print the result. `./test.sh` runs tests with sample data and type checks the app. `./test.sh --live` also queries the signed-in account and prints usage and dates locally. Redact those details before sharing the output.

This independent project is not affiliated with OpenAI or Apple.

## 中文

### 安装与使用

**运行要求**为 Apple 芯片 Mac、macOS 26 或更高版本，以及已登录的 Codex。应用会查找 ChatGPT 或 Codex 自带的 CLI，也会检查常见的 Homebrew 和本地安装路径。

1. [下载 1.4](https://github.com/feeey-zk/codex-usage-monitor-native-macos/releases/tag/v1.4)，解压后将 **Codex Glass.app** 拖入「应用程序」并打开。
2. 将组件拖到桌面上合适的位置。点击菜单栏百分比或右键点击组件，可查看完整日期、切换额度周期或隐藏组件。
3. 勾选「横排显示」可将方形布局改为单行。「外观」菜单提供桌面小组件和液态玻璃两种样式，配色可选浅色、深色或跟随系统。

1.4 版界面使用简体中文。安装包采用本机临时签名，未经 Apple 公证。如果 macOS 阻止打开，可先检查源码，再按[构建步骤](#从源码构建)在本机编译。

### 四个圆环

| 图标 | 读数 | 圆环进度 |
| --- | --- | --- |
| 终端 | 当前周期的剩余额度 | 剩余额度占比 |
| 波形 | 本机近 60 秒的平均输出速率，单位为 tok/s | 相对于本次运行期间最高 60 秒均速的比例 |
| 计时器 | 距下次自动重置的时间 | 剩余时间占整个额度周期的比例 |
| 票卡 | 图标中是可用张数，下方是最近到期时间 | 最近到期的卡还剩多少有效期 |

票卡在到期前 24 小时内变为橙色。将鼠标移到圆环上可查看详情，所有日期都按 Mac 本地时区显示。黄色感叹号表示同步失败，组件保留上次成功的读数，约一分钟后自动重试。缺少数据时显示“—”。

### 桌面行为

组件由 SwiftUI 和 AppKit 实现，运行在独立的桌面窗口中，打开应用即可显示，无需在系统组件库中添加。普通窗口可遮住它。进入调度中心时组件暂时隐藏，退出后回到原位。手动隐藏的组件会保持隐藏。应用默认不开启登录启动。

组件通过系统窗口所属进程、层级和尺寸判断调度中心是否展开，不采集屏幕图像或窗口标题。这一行为在 macOS 27.2.1 上测试过，其他系统版本可能有差异。

### 数据与隐私

- **账户额度**通过本机 Codex CLI 的 [App Server](https://learn.chatgpt.com/docs/app-server) 读取。组件仅发送初始化和 `account/rateLimits/read` 请求，通常每 5 分钟查询一次，在额度重置、卡片到期或系统唤醒时额外查询。组件不会兑换重置卡、发起模型请求或要求填写 API Key。
- **输出速率**每 2 秒采样一次，统计本机近 60 秒的输出 token，包含推理和并行会话。Codex 按批次写入计量数据，因此读数可能略有延迟。账户额度可反映其他设备的用量，速率只统计这台 Mac。
- **本地日志**来自 `~/.codex/sessions`。组件增量读取最近活跃的至多 16 个 JSONL 文件，每个文件每次最多读取约 2 MiB，单条计量事件上限为 64 KiB。高并发或日志快速增长时可能少计。组件不上传会话内容，不保存原始响应或凭据。
- **后台运行**时，隐藏组件会暂停日志采样和调度中心检测，菜单栏继续同步额度。屏幕休眠时暂停轮询。

### 从源码构建

需要 Apple 芯片 Mac、Swift 和 macOS 26 或更高版本的 SDK，无需第三方 Swift 依赖。

```sh
git clone https://github.com/feeey-zk/codex-usage-monitor-native-macos.git
cd codex-usage-monitor-native-macos
./test.sh
./build.sh "$HOME/Applications/Codex Glass.app"
```

目标路径需尚未被占用。省略目标路径时，脚本会在临时目录生成应用并输出路径。`./test.sh` 运行模拟数据测试和类型检查。`./test.sh --live` 还会查询当前登录账户，在本机终端显示用量和日期，分享输出前请隐去这些数据。

本项目独立开发，与 OpenAI 和 Apple 没有官方关联。
