import Darwin
import Foundation

struct MemTestResult {
    let kind: TestKind
    let isRead: Bool
    let scores: [String: Float]
    let sampleSeconds: [String: Double]
    let passes: [String: Int]
}

@MainActor
class MemoryBenchmarkEngine: ObservableObject {
    @Published var isRunning = false
    @Published var progressMessage = ""
    @Published var progressPercent = 0
    @Published var errorMessage: String?
    @Published var results: [String: MemTestResult] = [:]
    @Published var latencyResults: [MemoryTarget: Double] = [:]
    @Published private(set) var isLatencyRun = false

    private var stopped = false
    private var task: Task<Void, Never>?
    private let core = MemoryBenchCore()

    private let kiB: UInt64 = 1024
    private let miB: UInt64 = 1024 * 1024

    struct Config {
        var kind: TestKind = .all
        var iteration: Int = 5
        var testSizeMiB: UInt64 = 512
        var testSizeBytes: Int? = nil
        var sequentialBlockSizeBytes: Int? = nil
        var seqThread: Int = 8
        var randomThread: Int = 8
        var isRandom: Bool = true
        var interval: Int = 0
    }

    var config = Config()

    func start(kind: TestKind) {
        guard !isRunning else { return }
        config.kind = kind
        isRunning = true
        stopped = false
        errorMessage = nil
        progressMessage = ""

        // Only clear the results for the test being run. "All" clears everything.
        if kind == .all {
            results.removeAll()
        } else {
            results.removeValue(forKey: "\(kind.rawValue)-read")
            results.removeValue(forKey: "\(kind.rawValue)-write")
        }

        let cfg = config

        task = Task {
            await runBenchmark(cfg: cfg)
            await MainActor.run {
                self.isRunning = false
                if self.errorMessage == nil {
                    self.progressMessage = L10n.t("Done")
                }
            }
        }
    }

    func stop() {
        stopped = true
        task?.cancel()
    }

    /// Clears results whose labels depend on the selected memory target.
    func resetResults() {
        guard !isRunning else { return }
        results.removeAll()
    }

    func resetLatencyResults() {
        guard !isRunning else { return }
        latencyResults.removeAll()
    }

    func startLatency(layout: LatencyLayout = .random) {
        guard !isRunning else { return }
        isRunning = true
        isLatencyRun = true
        stopped = false
        errorMessage = nil
        progressMessage = ""
        latencyResults.removeAll()

        task = Task {
            await runLatency(layout: layout)
            await MainActor.run {
                self.isRunning = false
                self.isLatencyRun = false
                if self.errorMessage == nil {
                    self.progressMessage = L10n.t("Done")
                }
            }
        }
    }

    private func runLatency(layout: LatencyLayout) async {
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "measuring memory latency")
        defer { ProcessInfo.processInfo.endActivity(activity) }

        let core = self.core
        let loc = Localizer(code: L10n.languageCode)
        let targets: [(MemoryTarget, Int)] = [.l1, .l2, .main].map {
            ($0, $0.latencyBytes)
        }

        for (target, size) in targets {
            guard !stopped, errorMessage == nil else { break }
            progressMessage = "\(L10n.t("Latency")): \(target.title(loc))"

            // Build the chain and chase it on the same performance thread so
            // the L2 target stays in that core's cache.
            let outcome: (error: Int32, ns: Double) = await withCheckedContinuation {
                (continuation: CheckedContinuation<(Int32, Double), Never>) in
                DispatchQueue.global(qos: .userInitiated).async {
                    _ = pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0)
                    let prep = core.prepareLatency(size, layout: layout)
                    if prep != 0 {
                        _ = core.cleanup()
                        continuation.resume(returning: (prep, 0))
                        return
                    }
                    let ns = core.measureLatency()
                    _ = core.cleanup()
                    continuation.resume(returning: (0, ns))
                }
            }

            if outcome.error != 0 {
                errorMessage = String(format: L10n.t("Memory prepare failed (error %d)."), outcome.error)
                break
            }
            if !stopped, errorMessage == nil {
                latencyResults[target] = outcome.ns
            }
        }
    }

    private func runBenchmark(cfg: Config) async {
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "measuring memory performance")
        defer { ProcessInfo.processInfo.endActivity(activity) }

        let core = self.core
        let allTests: [TestKind] = cfg.kind == .all
            ? [.seqQT, .seq, .rnd4kQT, .rnd4k]
            : [cfg.kind]

        let testSize = cfg.testSizeBytes ?? Int(cfg.testSizeMiB * miB)

        for kind in allTests {
            guard !stopped, errorMessage == nil else { break }

            let blockSize: Int = (kind == .seqQT || kind == .seq)
                ? (cfg.sequentialBlockSizeBytes ?? Int(miB))
                : Int(4 * kiB)
            let isRandom = (kind == .rnd4kQT || kind == .rnd4k)
            let nt: Int = (kind == .seqQT) ? cfg.seqThread : (kind == .rnd4kQT) ? cfg.randomThread : 1

            for isRead in [true, false] {
                guard !stopped, errorMessage == nil else { break }
                await sendProgress(kind: kind, isRead: isRead, preparing: true, run: 0, of: 0)

                let prepResult = await withCheckedContinuation { (continuation: CheckedContinuation<Int32, Never>) in
                    DispatchQueue.global(qos: .userInitiated).async {
                        let r = core.prepare(testSize)
                        continuation.resume(returning: r)
                    }
                }
                if prepResult != 0 {
                    errorMessage = String(format: L10n.t("Memory prepare failed (error %d)."), prepResult)
                    _ = await withCheckedContinuation { (continuation: CheckedContinuation<Int32, Never>) in
                        DispatchQueue.global(qos: .userInitiated).async {
                            let r = core.cleanup()
                            continuation.resume(returning: r)
                        }
                    }
                    return
                }

                var scoreArrays: [String: [Float]] = [:]
                var timeArrays: [String: [Double]] = [:]
                var passArrays: [String: [Int]] = [:]
                for op in MemOperationType.allCases {
                    scoreArrays[op.rawValue] = []
                    timeArrays[op.rawValue] = []
                    passArrays[op.rawValue] = []
                }

                let rw: MemoryAccess = isRead ? .read : .write
                let sr: MemorySequential = isRandom ? .random : .sequential
                let value: MemoryValuePattern = cfg.isRandom ? .random : .zero

                for run in 1...cfg.iteration {
                    guard !stopped, errorMessage == nil else { break }
                    await sendProgress(kind: kind, isRead: isRead, preparing: false, run: run, of: cfg.iteration)

                    for op in MemOperationType.allCases {
                        guard !stopped else { break }
                        let kindEnum = memoryKind(from: op)
                        let sample = await withCheckedContinuation { (continuation: CheckedContinuation<MemorySample, Never>) in
                            DispatchQueue.global(qos: .userInitiated).async {
                                let r = core.measure(
                                    sequential: sr,
                                    access: rw,
                                    size: testSize,
                                    threadCount: nt,
                                    blockSize: blockSize,
                                    kind: kindEnum,
                                    pattern: value
                                )
                                continuation.resume(returning: r)
                            }
                        }
                        if !sample.verified {
                            errorMessage = isRead
                                ? L10n.t("Memory read verification failed.")
                                : L10n.t("Memory write verification failed.")
                            break
                        }
                        scoreArrays[op.rawValue]?.append(sample.gbps)
                        timeArrays[op.rawValue]?.append(sample.seconds)
                        passArrays[op.rawValue]?.append(sample.passes)
                    }
                }

                _ = await withCheckedContinuation { (continuation: CheckedContinuation<Int32, Never>) in
                    DispatchQueue.global(qos: .userInitiated).async {
                        let r = core.cleanup()
                        continuation.resume(returning: r)
                    }
                }

                if !stopped, errorMessage == nil {
                    var medianScores: [String: Float] = [:]
                    for (key, values) in scoreArrays {
                        medianScores[key] = values.median
                    }
                    var medianTimes: [String: Double] = [:]
                    for (key, values) in timeArrays {
                        medianTimes[key] = values.median
                    }
                    var passes: [String: Int] = [:]
                    for (key, values) in passArrays {
                        passes[key] = values.first ?? 0
                    }
                    let key = "\(kind.rawValue)-\(isRead ? "read" : "write")"
                    let result = MemTestResult(
                        kind: kind,
                        isRead: isRead,
                        scores: medianScores,
                        sampleSeconds: medianTimes,
                        passes: passes
                    )
                    results[key] = result
                }

                if !stopped, errorMessage == nil, cfg.interval > 0 {
                    await waitInterval(cfg.interval)
                }
            }
        }
    }

    private func memoryKind(from op: MemOperationType) -> MemoryKind {
        switch op {
        case .memmove: return .memmove
        case .temporal: return .temporal
        case .nonTemporal: return .nonTemporal
        #if arch(x86_64)
        case .rep: return .rep
        #endif
        }
    }

    private func sendProgress(kind: TestKind, isRead: Bool, preparing: Bool, run: Int, of: Int) async {
        let rw = isRead ? L10n.t("Read") : L10n.t("Write")
        let seq = L10n.t("Sequential")
        let rnd = L10n.t("Random")
        let kindStr: String
        switch kind {
        case .seqQT: kindStr = "\(seq) \(rw) T\(config.seqThread)"
        case .seq: kindStr = "\(seq) \(rw) T1"
        case .rnd4kQT: kindStr = "\(rnd) \(rw) T\(config.randomThread)"
        case .rnd4k: kindStr = "\(rnd) \(rw) T1"
        case .all: kindStr = "\(rw)"
        }
        if preparing {
            progressMessage = "\(L10n.t("Preparing")) \(kindStr)..."
        } else {
            progressMessage = "\(kindStr) [\(run)/\(of)]"
            progressPercent = of > 0 ? 100 * run / of : 0
        }
    }

    private func waitInterval(_ seconds: Int) async {
        for s in stride(from: seconds, through: 1, by: -1) {
            guard !stopped else { break }
            progressMessage = "\(L10n.t("Interval")) \(s)/\(seconds) \(L10n.t("second"))"
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
    }
}
