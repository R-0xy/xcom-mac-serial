# XCOM-Mac Serial Monitor · 类 XCOM 原生 macOS 串口调试助手

A lightweight, zero-dependency native macOS serial debugging utility written in Swift, SwiftUI, AppKit, and IOKit/POSIX `termios`, designed with the classic workflow of Windows **ALIENTEK XCOM** for embedded / STM32 / ESP32 / Arduino development on macOS.

轻量、零依赖的原生 macOS 串口调试助手，采用 Swift + SwiftUI + AppKit + IOKit/POSIX `termios` 独立实现，参考 Windows 经典工具 **正点原子 XCOM** 的交互布局，方便 macOS（Apple Silicon / Intel）嵌入式开发者进行串口通信与调试。

---

## Screenshots · 界面截图

### Light Mode · 单条收发与中文 UTF-8/GBK 通信

![XCOM-Mac Light Mode & Single Send](docs/screenshot-light.png)

### Dark Terminal & Multi-Command · 深色终端、HEX 16 进制显示与多条快捷发送

![XCOM-Mac Dark Terminal & Multi-Command](docs/screenshot-dark-multi.png)

---

## Origin & Attribution · 出处与说明

- **Original Inspiration / 原出处**：本工具的界面分区（左上接收区、左下发送/多条发送区、右侧串口参数栏、底部收发计数状态栏）与操作习惯参考自 **正点原子（ALIENTEK）开源/配套发布的 Windows 串口调试助手 XCOM（V2.8）**（[openedv.com](http://www.openedv.com) / [alientek.com](http://www.alientek.com)）。
- **Independent Clean-Room Implementation / 独立重写声明**：本项目为面向 macOS 的完全独立重写实现（Clean-Room Implementation），使用 Apple 原生框架与 POSIX 串口接口编写，**不包含也不分发**任何原版 Windows 可执行文件、源码或闭源资源，与正点原子官方无隶属关系。

---

## Features · 核心特性

- **Zero External Dependencies · 零第三方依赖**：仅依赖 macOS 系统自带的 Command Line Tools（`swiftc`），单脚本编译打包成可直接双击运行的 `XCOM-Mac.app`（约 1.2 MB）。
- **USB Serial Auto-Discovery & Hotplug · USB 串口自动识别与热插拔**：基于 IOKit 自动识别 CH340 / CP210x / FTDI / USB-CDC 串口，新插设备自动置顶并选中，默认过滤蓝牙等系统串口（可随时切换显示全部）。
- **Arbitrary Baud Rates & Full Line Config · 自定义波特率与完整串口参数**：通过 macOS `IOSSIOSPEED` 支持 `1200`～`921600` 及任意自定义波特率，支持 5/6/7/8 数据位、1/2 停止位、None/Odd/Even 校验、RTS/CTS 硬件流控。
- **MCU-Friendly DTR / RTS Control · 适配单片机自动下载电路**：打开串口后主动同步 DTR/RTS（默认取消断言），避免 macOS 打开 CH340 串口时误触发 STM32 / ESP32 一键下载电路导致板子停留在复位态；内置「复位设备」DTR 脉冲按钮。
- **UTF-8 / GBK / ASCII Streaming Decoder · 中文防乱码流式解码**：支持在 UTF-8、GBK（GB18030）、ASCII 间即时切换，跨包截断的多字节中文自动拼接，不出现半字乱码。
- **High-Throughput Log View · 高性能接收区**：底层采用 AppKit `NSTextView` 批量刷新与缓冲区上限裁剪，高频串口打印不卡顿；支持 **16 进制显示**、**时间戳**、**显示发送**、**自动滚屏**、**自动换行**、**浅色/深色配色切换**，以及保存为 `.txt` 文本或 `.bin` 原始字节流。
- **Single & Multi-Command Sending · 单条与多条快捷发送**：支持 **16 进制发送**、**发送新行（`\r\n` / `\n` / `\r`）**、**发送历史**、**定时发送（ms）**，以及 8 路 **多条预设指令**与勾选循环发送。

---

## Requirements · 运行与编译环境

- **macOS 13.0+**（Apple Silicon `arm64` 或 Intel `x86_64`）
- 编译源码需安装 Xcode Command Line Tools：
  ```sh
  xcode-select --install
  ```
- macOS 13+ 已内置常见 USB 转串口驱动（CH340 `AppleUSBCHCOM`、FTDI、CP210x、PL2303），插上设备即可免驱识别为 `/dev/cu.usbserial-*` 或 `/dev/cu.usbmodem*`。

---

## Build & Run · 编译与运行

```sh
git clone https://github.com/R-0xy/xcom-mac-serial.git
cd xcom-mac-serial

# 编译并打包到 ./build/XCOM-Mac.app
./build.sh

# 启动应用
open ./build/XCOM-Mac.app
```

可选参数：`./build.sh <输出目录> [arm64|x86_64]`。

---

## Keyboard Shortcuts · 快捷键

| Shortcut | Action / 功能 |
| --- | --- |
| `⌘ + Return` | 发送当前输入框内容 / Send |
| `⌘ + ⇧ + O` | 打开或关闭串口 / Open or Close Port |
| `⌘ + R` | 刷新串口列表 / Refresh Ports |
| `⌘ + K` | 清空接收区 / Clear Receive Log |
| `⌘ + ⇧ + 0` | RX/TX 字节计数清零 / Reset Counters |
| `⌘ + S` | 保存接收文本 / Save Log as Text |

---

## Automated Tests · 自动化测试

使用 macOS 虚拟终端对（POSIX `openpty`）测试 HEX 编解码、UTF-8/GBK 跨包拆字解码、全双工多包收发以及对端断开检测：

```sh
./Tests/run_tests.sh
```

---

## Project Structure · 目录结构

```text
.
├─ Sources/
│  ├─ SerialBridge.h       # POSIX ioctl / IOSSIOSPEED / termios C 桥接
│  ├─ SerialEngine.swift   # IOKit 串口发现、POSIX 全双工引擎与流式编解码
│  ├─ SerialViewModel.swift # 状态管理、热插拔监控、定时/多条发送与批量渲染
│  ├─ SerialLogView.swift  # 基于 AppKit NSTextView 的高性能日志视图
│  └─ XCOMApp.swift        # 类 XCOM 原生 SwiftUI 界面与菜单快捷键
├─ Tests/
│  ├─ SerialEngineTests.swift # POSIX PTY 虚拟串口自动化测试
│  └─ run_tests.sh         # 测试入口脚本
├─ docs/
│  ├─ screenshot-light.png      # 浅色模式与单条收发截图
│  └─ screenshot-dark-multi.png # 深色终端、HEX 与多条发送截图
├─ make_icon.swift         # 使用 CoreGraphics 动态生成 AppIcon.icns
├─ build.sh                # 一键编译、生成图标与打包 .app 脚本
├─ LICENSE                 # MIT License
└─ README.md
```

---

## License · 开源协议

Released under the [MIT License](LICENSE).
