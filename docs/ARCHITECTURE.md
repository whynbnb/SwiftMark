# Architecture

SwiftMark is a SwiftUI app with two targets:

- **SwiftMark** — the macOS app (SwiftUI, Swift 6)
- **CMemmark** — the memory benchmark core, written in C11

## Targets

### SwiftMark

```
SwiftMarkApp        App entry, Settings scene, menu commands
ContentView         Disk / Memory switcher (title bar toolbar)
Views/
  DiskMarkView      Disk benchmark screen
  MemoryMarkView    Memory benchmark screen
  SettingsView      Appearance & language settings
Components/
  BenchmarkButton   Run/Stop button
  ResultCellView    Result bars and rows
Engines/
  DiskBenchmarkEngine    POSIX disk benchmark
  MemoryBenchmarkEngine  Bridges to CMemmark
  CMemmarkBridge         @_silgen_name declarations
Helpers/
  SystemInfo        CPU / memory / disk information
  VolumeManager     Volume enumeration
  Localization      Appearance, language, string table
  AboutPanel        Custom About panel
  Common/Formatting Shared types and formatters
```

### CMemmark

The original C memory benchmark core (`mm_init` / `mm_prep` / `mm_memmark` /
`mm_cleanup`), plus a small `swift_atomic.c` used by the disk engine.

## Disk engine

`DiskBenchmarkEngine` reproduces the original AmorphousDiskMark measurement:

- Test file created on the selected volume with `F_PREALLOCATE` and opened with
  `F_NOCACHE` so the page cache does not distort results.
- `pread` / `pwrite` issued from `pthread` worker threads (queue depth = thread count).
- Wired 1 MiB I/O buffer via `mmap` + `mlock`; random offsets stored in a wired
  segment table and shuffled between iterations.
- A C atomic counter distributes segments across threads; elapsed time uses
  `mach_absolute_time`.
- Median of all iterations is reported in MB/s and IOPS.

The boot volume is written to `/tmp` (matching the original app), because the
root mount itself is not writable.

## Memory engine

`MemoryBenchmarkEngine` orchestrates the C core:

- `cm_init` once at startup, `cm_prep` before each read/write phase, `cm_cleanup`
  afterwards.
- Each operation (`memmove`, `temporal`, `non-temporal`, and `rep` on x86_64) is
  measured for every iteration; the median is kept.
- Blocking C calls are dispatched to a background queue so the main thread and
  UI stay responsive.

## Concurrency

The app builds in Swift 6 language mode with complete strict concurrency.

- Benchmark orchestration runs on the main actor and awaits background work.
- The disk engine's shared wired buffers are declared `nonisolated(unsafe)`;
  they are written before worker threads start and released after they join, so
  access is externally serialized.
- The stop flag is passed to `@Sendable` dispatch closures through a small
  `UnsafeSendable` wrapper.

## UI & localization

- The Disk / Memory switcher lives in the window toolbar. On macOS 26+ it is
  rendered as a Liquid Glass capsule.
- Appearance (`System` / `Light` / `Dark`) is stored in `@AppStorage` and applied
  with `preferredColorScheme`.
- Language (`System` / `English` / `中文`) is resolved to a `Localizer` injected
  through the environment; benchmark progress strings use the shared `L10n`
  helper.
- The About panel shows version 1.0, the repository link and the MIT notice.
