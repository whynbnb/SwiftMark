# Architecture

SwiftMark is a SwiftUI app with two targets:

- **SwiftMark** — the macOS app (SwiftUI, Swift 6)
- **CMemmark** — hand-written memory kernels (inline assembly) plus atomic helpers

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
  MemoryBenchmarkEngine  Orchestrates memory test phases
  MemoryBenchCore        Swift benchmark core (alloc, threads, timing)
Helpers/
  SystemInfo        CPU / memory / disk information
  VolumeManager     Volume enumeration
  Localization      Appearance, language, string table
  AboutPanel        Custom About panel
  Common/Formatting Shared types and formatters
```

### CMemmark

Only the memory-touching kernels remain in C, because the non-temporal hints
(`ldnp` / `stnp` on arm64, `movntdqa` / `movntdq` and `rep movsb` / `stosb` on
x86_64) require inline assembly that Swift cannot express:

- arm64: `tbread`, `ntbread`, `tbzero`, `ntbzero`
- x86_64: the same four plus SSE4.1 / AVX2 variants and `rbread` / `rbzero`
- `memzero` (a `bzero` wrapper used by the memmove write test)
- `memmark_timing_fence` (`dsb ish; isb` on arm64, `mfence` on x86_64)

`swift_atomic.c` provides small C11 atomics for the disk engine.

## Disk engine

`DiskBenchmarkEngine` implements a similar disk measurement approach:

- Test file created on the selected volume with `F_PREALLOCATE` and opened with
  `F_NOCACHE` so the page cache does not distort results.
- `pread` / `pwrite` issued from `pthread` worker threads (queue depth = thread count).
- Wired 8 MiB I/O buffer via `mmap` + `mlock`; per-I/O slices are rotated so
  concurrent threads do not share cache lines. Random offsets are stored in a
  wired segment table and shuffled between iterations.
- A C atomic counter distributes segments across threads; elapsed time uses
  `mach_absolute_time`.
- Write runs end with `F_FULLFSYNC` (falling back to `fsync`) after the end
  timestamp is captured, so committing the drive cache preserves write
  fidelity without being charged to the measured throughput.
- Median of all iterations is reported in MB/s and IOPS.

The boot volume is written to `/tmp` (matching the reference behavior), because the
root mount itself is not writable.

## Memory engine

`MemoryBenchmarkEngine` orchestrates the phases and `MemoryBenchCore` implements
the measurement:

- `MemoryBenchCore` owns the wired test buffer, the scratch buffer, the random
  byte source and the shuffled 4 KiB offset table. `prepare` maps and wires the
  buffers, `cleanup` releases them.
- Each operation (`memmove`, `temporal`, `non-temporal`, and `rep` on x86_64) is
  measured for every iteration; the median is kept.
- The target picker selects main memory or the performance-core L1/L2 cache
  (detected through `hw.perflevel0.*`). Cache targets use a sequential block
  size of target/8 — 16 KiB for the 128 KiB L1 and 2 MiB for the 16 MiB L2 —
  and cap the explicit worker count at 8; random tests stay at 4 KiB.
- The thread pickers offer Auto. Main memory uses `min(8, logical CPUs)`;
  cache targets use the performance-core count (capped at 8) so the workers
  stay on the cluster whose caches are measured. Explicit values remain
  available.
- The Latency action builds a single-cycle pointer chain with one node per
  64-byte line (Sattolo's algorithm) and measures dependent-load latency for
  L1, L2 and a 256 MiB main-memory target. The L2 target uses half of the
  detected cache so the chain, its TLB entries and the rest of the process do
  not evict each other; the label shows the actual working set. The chase loop
  is a small assembly kernel so debug builds do not add loop overhead, and the
  measuring thread requests `QOS_CLASS_USER_INTERACTIVE` so the cache targets
  stay on a performance core.
- The chain layout can be `Random` (one cycle over the whole working set) or
  `Page-local`. The page-local layout builds one cycle per page and links the
  pages in a random order, so 255 of every 256 hops stay in the same page but
  the next page is still unpredictable. Comparing the two separates cache
  latency from TLB-walk overhead without letting the prefetcher stream ahead.
- Worker threads are created before timing starts and wait on an atomic gate.
  The clock runs from gate release until the last worker signals completion via
  a condition variable, so thread creation and `pthread_join` are excluded.
- Workers request `QOS_CLASS_USER_INTERACTIVE` so macOS prefers performance
  cores; root uses `SCHED_FIFO` instead, because a scheduling-priority call
  opts the thread out of the QoS system.
- `memmark_timing_fence` runs before the start timestamp, before the end
  timestamp and before each worker reports completion. On arm64 this is
  `dsb ish; isb`, which drains pending stores, so non-temporal writes are
  finished before the clock stops.
- Each configuration is calibrated once: the first call times at least 1 GiB
  (repeating the scan as needed) to estimate the per-pass time, then repeats
  the scan so a measured sample lasts about 120 ms. The probe doubles as a
  warm-up and later iterations reuse the calibrated pass count. The block index
  wraps with a mask (the test sizes and block sizes are powers of two), so the
  access order is the single-pass order repeated and no per-pass barrier is
  required. The `limit * passes` accesses are split across workers with the
  remainder distributed, so a thread count that does not divide the block
  count still touches every block.
- Write samples are spot-checked after the timed interval: the first 8 bytes
  of every 4 KiB page must match the expected value (the broadcast pattern on
  arm64, zeros for zero patterns, and zeros on x86 for temporal / non-temporal
  kernels). The check is skipped for `memmove` / `rep` writes.
- Read samples are verified once per configuration by XOR-folding the buffer
  (`memmark_xor`) and comparing the result with the checksum of the data the
  setup wrote. Read kernels only load, so any mismatch means the read path (or
  the setup) modified memory it should not have. The fold runs after the timed
  interval and its result is not part of the measurement.
- Work is dispatched to a background queue so the main thread and UI stay
  responsive.

The kernels themselves are still called from C (`@_silgen_name` declarations);
only the orchestration is Swift.

## Concurrency

The app builds in Swift 6 language mode with complete strict concurrency.

- Benchmark orchestration runs on the main actor and awaits background work.
- The disk engine's shared wired buffers are declared `nonisolated(unsafe)`;
  they are written before worker threads start and released after they join, so
  access is externally serialized.
- The stop flag is passed to `@Sendable` dispatch closures through a small
  `UnsafeSendable` wrapper.
- `MemoryBenchCore` owns mutable raw pointers and is marked
  `@unchecked Sendable`; the engine calls it serially, so no internal lock is
  needed.

## UI & localization

- The Disk / Memory switcher lives in the window toolbar. On macOS 26+ it is
  rendered as a Liquid Glass capsule.
- Appearance (`System` / `Light` / `Dark`) is stored in `@AppStorage` and applied
  with `preferredColorScheme`.
- Language (`System` / `English` / `中文`) is resolved to a `Localizer` injected
  through the environment; benchmark progress strings use the shared `L10n`
  helper.
- The About panel shows version 1.0, the repository link and the MIT notice.
