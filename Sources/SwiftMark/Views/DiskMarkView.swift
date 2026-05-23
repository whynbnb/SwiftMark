import SwiftUI

struct DiskMarkView: View {
    @StateObject private var engine = DiskBenchmarkEngine()
    @StateObject private var volumeManager = VolumeManager()

    @AppStorage("DMIteration") private var iteration = 5
    @AppStorage("DMMiBSize") private var testSizeMiB = 1024
    @AppStorage("DMSeqQD") private var seqQD = 8
    @AppStorage("DMRandomQD") private var randomQD = 64
    @AppStorage("DMUnitType") private var unitTypeRaw = 0
    @AppStorage("DMIsRandom") private var isRandom = true
    @AppStorage("DMInterval") private var interval = 5
    @AppStorage("DMDuration") private var duration = 5

    private var unitType: UnitType {
        UnitType(rawValue: unitTypeRaw) ?? .mbps
    }

    private let testLabels = [
        "SEQ1M QD8",
        "SEQ1M QD1",
        "RND4K QD64",
        "RND4K QD1"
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
            Text(SystemInfo.diskInfoString)
                .font(.system(.caption2, design: .monospaced))
                .foregroundColor(.secondary)
            Spacer()
            Text("SwiftMark Disk")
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
                    Text("4 GiB").tag(4096)
                }
                .frame(width: 90)

                Text("Drive:").gridColumnAlignment(.trailing)
                Picker("", selection: $volumeManager.selectedVolumeIndex) {
                    ForEach(volumeManager.volumes.indices, id: \.self) { i in
                        let v = volumeManager.volumes[i]
                        Text("\(v.volumeName) - \(v.deviceModel)")
                            .tag(i)
                    }
                }
                .frame(minWidth: 120)
            }

            GridRow {
                Text("Unit:").gridColumnAlignment(.trailing)
                Picker("", selection: $unitTypeRaw) {
                    Text("MB/s").tag(0)
                    Text("IOPS").tag(1)
                }
                .frame(width: 70)

                Text("Data:").gridColumnAlignment(.trailing)
                Picker("", selection: $isRandom) {
                    Text("Random").tag(true)
                    Text("0 Fill").tag(false)
                }
                .frame(width: 90)

                Text("Seq QD:").gridColumnAlignment(.trailing)
                Picker("", selection: $seqQD) {
                    ForEach([1, 2, 4, 8, 16, 32, 64, 128, 256, 512], id: \.self) { Text("\($0)").tag($0) }
                }
                .frame(width: 70)

                Text("Rnd QD:").gridColumnAlignment(.trailing)
                Picker("", selection: $randomQD) {
                    ForEach([1, 2, 4, 8, 16, 32, 64, 128, 256, 512], id: \.self) { Text("\($0)").tag($0) }
                }
                .frame(width: 70)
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
                DiskResultRowView(
                    label: testLabels[i],
                    readResult: engine.results[readKey],
                    writeResult: engine.results[writeKey],
                    unitType: unitType,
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
        engine.config = DiskBenchmarkEngine.Config(
            kind: kind,
            iteration: iteration,
            testSizeMiB: UInt64(testSizeMiB),
            seqQD: seqQD,
            randomQD: randomQD,
            isRandom: isRandom,
            interval: interval,
            duration: duration,
            path: volumeManager.selectedPath
        )
        engine.start(kind: kind)
    }
}
