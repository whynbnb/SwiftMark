<div align="center">
  <img src="SwiftMark/Resources/Assets.xcassets/AppIcon.appiconset/icon_512.png" width="128" height="128" alt="SwiftMark 图标">
</div>

# SwiftMark

[English](README.md) | **中文**

> Vibe Coding 而成（DeepSeek V4.1 Flash 1017 / OpenCode）

原生 macOS 磁盘与内存性能测试工具，使用 SwiftUI 构建。SwiftMark 将 [Katsura Shareware](https://katsurashareware.com/) 出品的 AmorphousDiskMark 与 AmorphousMemoryMark 的测试逻辑移植到 Swift，并复用原版 C 内存测试核心。

**版本 1.0**

## 功能

- **磁盘测试** — 顺序 / 随机、QD1 / QDn、读 / 写、MB/s 或 IOPS
- **内存测试** — 顺序 / 随机、多线程、memmove / temporal / non-temporal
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

## 许可证

[MIT](LICENSE) © 2026 whynbnb

第三方声明：[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)

## 链接

<https://github.com/whynbnb/SwiftMark>
