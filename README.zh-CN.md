<div align="center">
  <img src="SwiftMark/Resources/Assets.xcassets/AppIcon.appiconset/icon_512.png" width="128" height="128" alt="SwiftMark 图标">
</div>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-yellow.svg" alt="License: MIT"></a>
  <a href="https://www.swift.org"><img src="https://img.shields.io/badge/Swift-6-F05138.svg?logo=swift&logoColor=white" alt="Swift 6"></a>
  <a href="https://www.apple.com/macos/"><img src="https://img.shields.io/badge/macOS-15%2B-000000.svg?logo=apple&logoColor=white" alt="macOS 15+"></a>
</p>

# SwiftMark

[English](README.md) | **中文**

> Vibe Coding 而成（DeepSeek V4.1 Flash 1214 / OpenCode / HITL）

原生 macOS 磁盘与内存性能测试工具，使用 SwiftUI 构建，内存测试的内核由手写汇编实现。

> **说明** — 测试结果会受硬件、macOS 版本、后台负载、电源状态和温度等因素影响，仅供参考。

<p align="center">
  <img src="docs/images/memory-benchmark-zh.png" width="900" alt="SwiftMark 内存带宽与延迟测试界面">
</p>

## 功能

- **磁盘测试** — 顺序 / 随机、QD1 / QDn、读 / 写、MB/s 或 IOPS
- **内存测试** — 顺序 / 随机、自动或手动线程数、memmove / temporal / non-temporal，可选择主内存或 L1/L2 缓存，并支持指针追逐延迟测试（随机或页内局部链）
- 可选择目标磁盘与测试大小
- 原生 macOS 界面，macOS 26+ 使用液态玻璃工具栏
- 系统 / 浅色 / 深色外观
- 中文 / 英文界面

## 环境要求

- macOS 15 及以上
- Swift 6 工具链（Xcode 16 及以上）

## 构建

```bash
open SwiftMark.xcodeproj
```

Xcode 工程由 [XcodeGen](https://github.com/yonaskolb/XcodeGen) 根据 `project.yml` 生成：

```bash
xcodegen generate
xcodebuild -project SwiftMark.xcodeproj -scheme SwiftMark build
```

详见 [docs/BUILD.md](docs/BUILD.md)。

## 文档

- [构建与运行](docs/BUILD.md)
- [架构说明](docs/ARCHITECTURE.md)

## 鸣谢

SwiftMark 是一个独立的 Swift 实现，功能上与 [Katsura Shareware](https://katsurashareware.com/) 出品的两个 MIT 开源 macOS 工具类似：

- **AmorphousDiskMark** — © hkatsura，MIT
- **AmorphousMemoryMark** — © hkatsura，MIT

SwiftMark 并非这两个应用的官方移植版，也非原样照搬，而是功能相近的独立实现。

## 许可证

[MIT](LICENSE) © 2026 whynbnb


## 链接

<https://github.com/whynbnb/SwiftMark>
