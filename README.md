<div align="center">
  <img src="SwiftMark/Resources/Assets.xcassets/AppIcon.appiconset/icon_512.png" width="128" height="128" alt="SwiftMark icon">
</div>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-yellow.svg" alt="License: MIT"></a>
  <a href="https://www.swift.org"><img src="https://img.shields.io/badge/Swift-6-F05138.svg?logo=swift&logoColor=white" alt="Swift 6"></a>
  <a href="https://www.apple.com/macos/"><img src="https://img.shields.io/badge/macOS-15%2B-000000.svg?logo=apple&logoColor=white" alt="macOS 15+"></a>
</p>

# SwiftMark

**English** | [中文](README.zh-CN.md)

> Vibe-coded with DeepSeek V4.1 Flash 1214 / OpenCode / HITL.

A native macOS disk & memory benchmark built with SwiftUI, powered by hand-written assembly memory kernels.

> **Note** — Benchmark results depend on the machine, macOS version, background load, power state and thermal conditions. They are provided for reference only.

<p align="center">
  <img src="docs/images/memory-benchmark-en.png" width="900" alt="SwiftMark memory benchmark with bandwidth and latency results">
</p>

## Features

- **Disk benchmark** — sequential and random, QD1 / QDn, read and write, MB/s or IOPS
- **Memory benchmark** — sequential and random, automatic or manual thread counts, memmove / temporal / non-temporal, main memory or L1/L2 cache targets, plus pointer-chase latency with random or page-local chains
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

## Acknowledgements

SwiftMark is an independent Swift implementation whose functionality is similar to two MIT-licensed macOS tools by [Katsura Shareware](https://katsurashareware.com/):

- **AmorphousDiskMark** — © hkatsura, MIT
- **AmorphousMemoryMark** — © hkatsura, MIT

SwiftMark is not an official port or a verbatim copy of these applications; it is a separate implementation with comparable features.

## License

[MIT](LICENSE) © 2026 whynbnb


## Link

<https://github.com/whynbnb/SwiftMark>
