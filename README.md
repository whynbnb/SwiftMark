<div align="center">
  <img src="SwiftMark/Resources/Assets.xcassets/AppIcon.appiconset/icon_512.png" width="128" height="128" alt="SwiftMark icon">
</div>

# SwiftMark

**English** | [中文](README.zh-CN.md)

> Vibe-coded with DeepSeek V4.1 Flash 1017 / OpenCode.

A native macOS disk & memory benchmark built with SwiftUI. SwiftMark ports the measurement logic of AmorphousDiskMark and AmorphousMemoryMark by [Katsura Shareware](https://katsurashareware.com/) to Swift, and reuses the original C memory benchmark core.

**Version 1.0**

## Features

- **Disk benchmark** — sequential and random, QD1 / QDn, read and write, MB/s or IOPS
- **Memory benchmark** — sequential and random, multi-threaded, memmove / temporal / non-temporal
- Pick the target volume and test size
- Native macOS UI, with a Liquid Glass toolbar on macOS 26+
- System / Light / Dark appearance
- English and Simplified Chinese interface

## Requirements

- macOS 15 or later
- Swift 6 toolchain (Xcode 16 or later)

## Build

```bash
open SwiftMark.xcodeproj
```

The Xcode project is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```bash
xcodegen generate
xcodebuild -project SwiftMark.xcodeproj -scheme SwiftMark build
```

See [docs/BUILD.md](docs/BUILD.md) for details.

## Documentation

- [Build & Run](docs/BUILD.md)
- [Architecture](docs/ARCHITECTURE.md)

## License

[MIT](LICENSE) © 2026 whynbnb

Third-party notices: [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)

## Link

<https://github.com/whynbnb/SwiftMark>
