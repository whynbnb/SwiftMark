# Build & Run

## Requirements

- macOS 15 or later
- Xcode 16 or later (Swift 6)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) — only needed to regenerate the project

## Open in Xcode

```bash
open SwiftMark.xcodeproj
```

Select the **SwiftMark** scheme and press ⌘R.

## Command-line build

```bash
xcodebuild -project SwiftMark.xcodeproj \
           -scheme SwiftMark \
           -configuration Debug \
           -destination 'platform=macOS' build
```

For local builds the project disables code signing (`CODE_SIGNING_ALLOWED=NO`).
Enable signing and set your team before distributing.

## Regenerating the Xcode project

`project.yml` is the source of truth for the Xcode project. After adding/removing
files or changing targets, regenerate it:

```bash
xcodegen generate
```

## Swift Package Manager

The Swift sources can also be built without Xcode:

```bash
swift build
```

The SwiftPM build produces a bare executable. The app icon, `Info.plist` and the
Settings scene live in the Xcode app target; use the Xcode project for the full app.

## Configuration

| Item | Value |
| --- | --- |
| Bundle identifier | `me.whynbnb.SwiftMark` |
| Marketing version | `1.0` |
| Minimum macOS | `15.0` |
| Swift language mode | `6` |
| Strict concurrency | `complete` |

The app is intentionally **not sandboxed**: it writes benchmark files to the
selected volume and reads system information. Hardened runtime is also disabled
for local development.

## Project layout

```
SwiftMark.xcodeproj/   Generated Xcode project
project.yml            XcodeGen specification
Package.swift          SwiftPM manifest
SwiftMark/             SwiftUI app sources
  Components/          Reusable views
  Engines/             Disk & memory benchmark engines
  Helpers/             System info, volumes, localization
  Views/               Disk, memory and settings screens
  Resources/           Assets (app icon)
CMemmark/              Memory kernels (inline asm) and C11 atomics
docs/                  Documentation
```
