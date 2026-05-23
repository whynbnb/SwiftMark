import SwiftUI

struct MemoryMarkView: View {
    @StateObject private var engine = MemoryBenchmarkEngine()

    @AppStorage("MMIteration") private var iteration = 5
    @AppStorage("MMSize") private var testSizeMiB = 512
    @AppStorage("MMSeqThread") private var seqThread = 8
    @AppStorage("MMRandomThread") private var randomThread = 8
    @AppStorage("MMIsRandom") private var isRandom = true
    @AppStorage("MMInterval") private var interval = 0
    @AppStorage("MMOperationType") private var operationTypeRaw = "temporal"

    private var operationType: MemOperationType {
        MemOperationType(rawValue: operationTypeRaw) ?? .temporal
    }

    private let testLabels = [
        "SEQ1M T8",
        "SEQ1M T1",
        "RND4K T8",
        "RND4K T1"
    ]

    private let testKinds: [TestKind] = [.seqQT, .seq, .rnd4kQT, .rnd4k]

    var body: some View {
        VStack(spacing: 8) {
            headerSection
            configSection
            buttonSection
            resultSection
            progressSection
        }
        .padding(12)
    }

    private var headerSection: some View {
        HStack {
            Text(SystemInfo.memoryInfoString)
                .font(.system(.caption2, design: .monospaced))
                .foregroundColor(.secondary)
            Spacer()
            Text("SwiftMark Memory")
                .font(.system(.headline, design: .rounded))
        }
    }

    private var configSection: some View {
        Grid(horizontalSpacing: 8, verticalSpacing: 4) {
            GridRow {
                Text("Iteration:").gridColumnAlignment(.trailing)
                Picker("", selection: $iteration) {
                    ForEach(1...10, id: \.self) { Text("\($0)x") }
                }
                .frame(width: 70)

                Text("Size:").gridColumnAlignment(.trailing)
                Picker("", selection: $testSizeMiB) {
                    Text("64 MiB").tag(64)
                    Text("128 MiB").tag(128)
                    Text("256 MiB").tag(256)
                    Text("512 MiB").tag(512)
                    Text("1 GiB").tag(1024)
                    Text("2 GiB").tag(2048)
                }
                .frame(width: 90)

                Text("Operation:").gridColumnAlignment(.trailing)
                Picker("", selection: $operationTypeRaw) {
                    ForEach(MemOperationType.allCases, id: \.rawValue) { op in
                        Text(op.rawValue).tag(op.rawValue)
                    }
                }
                .frame(width: 120)
            }

            GridRow {
                Text("Data:").gridColumnAlignment(.trailing)
                Picker("", selection: $isRandom) {
                    Text("Random").tag(true)
                    Text("0 Fill").tag(false)
                }
                .frame(width: 70)

                Text("Seq T:").gridColumnAlignment(.trailing)
                Picker("", selection: $seqThread) {
                    ForEach(1...64, id: \.self) { Text("\($0)").tag($0) }
                }
                .frame(width: 70)

                Text("Rnd T:").gridColumnAlignment(.trailing)
                Picker("", selection: $randomThread) {
                    ForEach(1...64, id: \.self) { Text("\($0)").tag($0) }
                }
                .frame(width: 70)

                Spacer()
            }
        }
    }

    private var buttonSection: some View {
        HStack(spacing: 8) {
            BenchmarkButton(
                title: "All",
                isActive: true,
                isRunning: engine.isRunning
            ) { startTest(.all) }

            ForEach(0..<4, id: \.self) { i in
                BenchmarkButton(
                    title: testLabels[i],
                    isActive: false,
                    isRunning: engine.isRunning
                ) { startTest(testKinds[i]) }
            }
        }
    }

    private var resultSection: some View {
        VStack(spacing: 4) {
            HStack(spacing: 0) {
                Spacer()
                    .frame(width: 100)
                Text("Read")
                    .font(.system(.caption, design: .monospaced, weight: .bold))
                    .frame(maxWidth: .infinity)
                Text("Write")
                    .font(.system(.caption, design: .monospaced, weight: .bold))
                    .frame(maxWidth: .infinity)
            }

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
    }

    private var progressSection: some View {
        HStack {
            Text(engine.progressMessage)
                .font(.system(.caption2, design: .monospaced))
                .foregroundColor(.secondary)
                .lineLimit(1)
            Spacer()
        }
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
            seqThread: seqThread,
            randomThread: randomThread,
            isRandom: isRandom,
            interval: interval
        )
        engine.start(kind: kind)
    }
}
