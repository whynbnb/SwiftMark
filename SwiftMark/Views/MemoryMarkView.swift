import SwiftUI

struct MemoryMarkView: View {
    @Environment(\.loc) private var loc

    @ObservedObject var engine: MemoryBenchmarkEngine

    @AppStorage("MMIteration") private var iteration = 5
    @AppStorage("MMSize") private var testSizeMiB = 512
    @AppStorage("MMSeqThread") private var seqThread = 0
    @AppStorage("MMRandomThread") private var randomThread = 0
    @AppStorage("MMIsRandom") private var isRandom = true
    @AppStorage("MMInterval") private var interval = 0
    @AppStorage("MMOperationType") private var operationTypeRaw = "temporal"
    @AppStorage("MMTarget") private var targetRaw = MemoryTarget.main.rawValue
    @AppStorage("MMLatencyLayout") private var latencyLayoutRaw = LatencyLayout.random.rawValue

    private var operationType: MemOperationType {
        MemOperationType(rawValue: operationTypeRaw) ?? .temporal
    }

    private var target: MemoryTarget {
        MemoryTarget(rawValue: targetRaw) ?? .main
    }

    private var latencyLayout: LatencyLayout {
        LatencyLayout(rawValue: latencyLayoutRaw) ?? .random
    }

    private var targetSizeBytes: Int? {
        target.bytes
    }

    private var effectiveSeqThread: Int {
        seqThread == 0 ? target.autoThreadCount : min(seqThread, maxThreads)
    }

    private var effectiveRandomThread: Int {
        randomThread == 0 ? target.autoThreadCount : min(randomThread, maxThreads)
    }

    private var testLabels: [String] {
        let seq = target.shortBlockLabel
        return [
            "SEQ\(seq) T\(effectiveSeqThread)",
            "SEQ\(seq) T1",
            "RND4K T\(effectiveRandomThread)",
            "RND4K T1"
        ]
    }

    private var maxThreads: Int {
        target == .main ? 64 : 8
    }

    private let testKinds: [TestKind] = [.seqQT, .seq, .rnd4kQT, .rnd4k]

    private static let allSizeOptions = [64, 128, 256, 512, 1024, 2048]

    private var maxTestSizeMiB: Int {
        max(64, Int(SystemInfo.memSize / 8 / 1024 / 1024))
    }

    private var sizeOptions: [Int] {
        Self.allSizeOptions.filter { $0 <= maxTestSizeMiB }
    }

    private func sizeLabel(_ mib: Int) -> String {
        mib >= 1024 ? "\(mib / 1024) GiB" : "\(mib) MiB"
    }

    private func cacheSizeLabel(_ bytes: Int) -> String {
        let kib = max(bytes, 0) / 1024
        return kib >= 1024 ? "\(kib / 1024) MiB" : "\(kib) KiB"
    }

    var body: some View {
        VStack(spacing: 0) {
            systemInfoBar
            SystemConditionBanner()
            Divider()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 12) {
                    configSection
                    buttonSection
                    resultSection
                    latencySection
                }
                .padding(16)
            }

            Divider()
            progressSection
        }
        .onAppear { clampTestSize() }
        .onChange(of: targetRaw) { _, _ in
            if target != .main {
                seqThread = min(seqThread, maxThreads)
                randomThread = min(randomThread, maxThreads)
            }
            engine.resetResults()
        }
        .onChange(of: latencyLayoutRaw) { _, _ in
            engine.resetLatencyResults()
        }
        .onChange(of: seqThread) { _, _ in
            engine.resetResults()
        }
        .onChange(of: randomThread) { _, _ in
            engine.resetResults()
        }
    }

    private func clampTestSize() {
        if testSizeMiB > maxTestSizeMiB {
            testSizeMiB = maxTestSizeMiB
        }
    }

    private var systemInfoBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "memorychip")
                .font(.system(size: 11))
                .foregroundColor(.secondary)
            Text(SystemInfo.memoryInfoString)
                .font(.system(size: 11, weight: .regular, design: .monospaced))
                .foregroundColor(.secondary)
                .lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(Color(nsColor: .underPageBackgroundColor).opacity(0.3))
    }

    private var configSection: some View {
        Grid(horizontalSpacing: 12, verticalSpacing: 6) {
            GridRow {
                configLabel(loc("Iterations"))
                Picker("", selection: $iteration) {
                    ForEach(1...10, id: \.self) { Text("\($0)x") }
                }
                .labelsHidden()
                .frame(width: 72)
                .disabled(engine.isRunning)

                configLabel(loc("Test Size"))
                if let targetSize = targetSizeBytes {
                    Text(cacheSizeLabel(targetSize))
                        .font(.system(size: 11, weight: .regular, design: .monospaced))
                        .frame(width: 96, alignment: .leading)
                        .foregroundColor(.secondary)
                } else {
                    Picker("", selection: $testSizeMiB) {
                        ForEach(sizeOptions, id: \.self) { size in
                            Text(sizeLabel(size)).tag(size)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 96)
                    .disabled(engine.isRunning)
                }

                configLabel(loc("Operation"))
                Picker("", selection: $operationTypeRaw) {
                    ForEach(MemOperationType.allCases, id: \.rawValue) { op in
                        Text(op.rawValue).tag(op.rawValue)
                    }
                }
                .labelsHidden()
                .frame(width: 120)
                .disabled(engine.isRunning)
            }

            GridRow {
                configLabel(loc("Data"))
                Picker("", selection: $isRandom) {
                    Text(loc("Random")).tag(true)
                    Text(loc("0 Fill")).tag(false)
                }
                .labelsHidden()
                .frame(width: 84)
                .disabled(engine.isRunning)

                configLabel(loc("Seq T"))
                Picker("", selection: $seqThread) {
                    Text("\(loc("Auto")) (\(target.autoThreadCount))").tag(0)
                    ForEach(1...maxThreads, id: \.self) { Text("\($0)").tag($0) }
                }
                .labelsHidden()
                .frame(width: 84)
                .disabled(engine.isRunning)

                configLabel(loc("Rnd T"))
                Picker("", selection: $randomThread) {
                    Text("\(loc("Auto")) (\(target.autoThreadCount))").tag(0)
                    ForEach(1...maxThreads, id: \.self) { Text("\($0)").tag($0) }
                }
                .labelsHidden()
                .frame(width: 84)
                .disabled(engine.isRunning)

                Spacer()
            }

            GridRow {
                configLabel(loc("Interval"))
                Picker("", selection: $interval) {
                    ForEach([0, 1, 2, 3, 5, 10, 15, 30], id: \.self) {
                        Text("\($0)s").tag($0)
                    }
                }
                .labelsHidden()
                .frame(width: 72)
                .disabled(engine.isRunning)

                configLabel(loc("Target"))
                Picker("", selection: $targetRaw) {
                    ForEach(MemoryTarget.allCases) { target in
                        Text(target.title(loc)).tag(target.rawValue)
                    }
                }
                .labelsHidden()
                .frame(width: 140)
                .disabled(engine.isRunning)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.5))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.3), lineWidth: 0.5)
        )
    }

    private var buttonSection: some View {
        HStack(spacing: 6) {
            BenchmarkButton(
                title: loc("All"),
                isActive: !engine.isLatencyRun,
                isRunning: engine.isRunning
            ) { startTest(.all) }

            ForEach(0..<4, id: \.self) { i in
                BenchmarkButton(
                    title: testLabels[i],
                    isActive: false,
                    isRunning: engine.isRunning
                ) { startTest(testKinds[i]) }
            }

            BenchmarkButton(
                title: loc("Latency"),
                isActive: engine.isLatencyRun,
                isRunning: engine.isRunning
            ) { startLatency() }
        }
    }

    private static let latencyTargets: [MemoryTarget] = [.l1, .l2, .main]

    private var latencySection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(loc("Latency (pointer chase)"))
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundColor(.secondary)
                Spacer(minLength: 0)
                Picker("", selection: $latencyLayoutRaw) {
                    ForEach(LatencyLayout.allCases) { layout in
                        Text(layout.title(loc)).tag(layout.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 160)
                .disabled(engine.isRunning)
            }

            ForEach(Self.latencyTargets, id: \.self) { target in
                HStack(spacing: 8) {
                    Text(latencyTargetLabel(target))
                        .font(.system(size: 11, weight: .regular, design: .monospaced))
                        .foregroundColor(.secondary)
                        .frame(width: 200, alignment: .leading)
                    Text(latencyValue(target))
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.5))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.3), lineWidth: 0.5)
        )
    }

    private func latencyTargetLabel(_ target: MemoryTarget) -> String {
        switch target {
        case .l1:
            return "L1 (\(cacheSizeLabel(target.latencyBytes)))"
        case .l2:
            return "L2 (\(cacheSizeLabel(target.latencyBytes)))"
        case .main:
            return "\(loc("Main Memory")) (256 MiB)"
        }
    }

    private func latencyValue(_ target: MemoryTarget) -> String {
        guard let ns = engine.latencyResults[target], ns > 0 else {
            return "---"
        }
        return String(format: "%.1f ns", ns)
    }

    private var resultSection: some View {
        VStack(spacing: 4) {
            resultHeader
            Divider()
            ForEach(0..<4, id: \.self) { i in
                let kind = testKinds[i]
                let readKey = "\(kind.rawValue)-read"
                let writeKey = "\(kind.rawValue)-write"
                MemResultRowView(
                    label: testLabels[i],
                    readResult: engine.results[readKey],
                    writeResult: engine.results[writeKey],
                    operationType: operationType,
                    isActive: !engine.isRunning || engine.results[readKey] != nil
                )
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.5))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.3), lineWidth: 0.5)
        )
    }

    private var resultHeader: some View {
        HStack(spacing: 8) {
            Text("")
                .frame(width: 108, alignment: .leading)
            Text(loc("Read"))
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity)
            Text(loc("Write"))
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity)
        }
    }

    private var progressSection: some View {
        HStack {
            if engine.isRunning {
                ProgressView()
                    .scaleEffect(0.6)
                    .frame(width: 16, height: 16)
            }
            if let error = engine.errorMessage {
                Text(error)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundColor(.red)
                    .lineLimit(2)
            } else {
                Text(engine.progressMessage)
                    .font(.system(size: 10, weight: .regular, design: .monospaced))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(Color(nsColor: .underPageBackgroundColor).opacity(0.3))
    }

    private func configLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(.secondary)
            .gridColumnAlignment(.trailing)
    }

    private func startLatency() {
        if engine.isRunning {
            engine.stop()
            return
        }
        engine.startLatency(layout: latencyLayout)
    }

    private func startTest(_ kind: TestKind) {
        if engine.isRunning {
            engine.stop()
            return
        }
        let maxSizeMiB = UInt64(SystemInfo.memSize / 8 / 1024 / 1024)
        let safeSize = min(UInt64(testSizeMiB), maxSizeMiB)

        engine.config = MemoryBenchmarkEngine.Config(
            kind: kind,
            iteration: iteration,
            testSizeMiB: safeSize,
            testSizeBytes: targetSizeBytes,
            sequentialBlockSizeBytes: target.sequentialBlockSize,
            seqThread: effectiveSeqThread,
            randomThread: effectiveRandomThread,
            isRandom: isRandom,
            interval: interval
        )
        engine.start(kind: kind)
    }
}
