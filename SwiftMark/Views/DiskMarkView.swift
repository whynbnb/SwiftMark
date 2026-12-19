import SwiftUI

struct DiskMarkView: View {
    @Environment(\.loc) private var loc

    @ObservedObject var engine: DiskBenchmarkEngine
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

    private var testLabels: [String] {
        [
            "SEQ1M QD\(seqQD)",
            "SEQ1M QD1",
            "RND4K QD\(randomQD)",
            "RND4K QD1"
        ]
    }

    private let testKinds: [TestKind] = [.seqQT, .seq, .rnd4kQT, .rnd4k]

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
                }
                .padding(16)
            }

            Divider()
            progressSection
        }
        .onChange(of: seqQD) { _, _ in engine.resetResults() }
        .onChange(of: randomQD) { _, _ in engine.resetResults() }
    }

    private var systemInfoBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "desktopcomputer")
                .font(.system(size: 11))
                .foregroundColor(.secondary)
            Text(volumeManager.selectedVolume.map { SystemInfo.diskInfoString(for: $0, freeLabel: loc("Free")) } ?? loc("No Drive Selected"))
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
                Picker("", selection: $testSizeMiB) {
                    Text("64 MiB").tag(64)
                    Text("128 MiB").tag(128)
                    Text("256 MiB").tag(256)
                    Text("512 MiB").tag(512)
                    Text("1 GiB").tag(1024)
                    Text("2 GiB").tag(2048)
                    Text("4 GiB").tag(4096)
                }
                .labelsHidden()
                .frame(width: 96)
                .disabled(engine.isRunning)

                configLabel(loc("Drive"))
                Picker("", selection: $volumeManager.selectedVolumeIndex) {
                    ForEach(volumeManager.volumes.indices, id: \.self) { i in
                        let v = volumeManager.volumes[i]
                        Text("\(v.volumeName) — \(v.deviceModel)\(v.isReadOnly && !v.isBootVolume ? " (\(loc("Read-only")))" : "")")
                            .tag(i)
                    }
                }
                .labelsHidden()
                .frame(minWidth: 120)
                .disabled(engine.isRunning)
            }

            GridRow {
                configLabel(loc("Unit"))
                Picker("", selection: $unitTypeRaw) {
                    Text("MB/s").tag(0)
                    Text("IOPS").tag(1)
                }
                .labelsHidden()
                .frame(width: 72)
                .disabled(engine.isRunning)

                configLabel(loc("Data"))
                Picker("", selection: $isRandom) {
                    Text(loc("Random")).tag(true)
                    Text(loc("0 Fill")).tag(false)
                }
                .labelsHidden()
                .frame(width: 96)
                .disabled(engine.isRunning)

                configLabel(loc("Seq QD"))
                Picker("", selection: $seqQD) {
                    ForEach([1, 2, 4, 8, 16, 32, 64, 128, 256, 512], id: \.self) {
                        Text("\($0)").tag($0)
                    }
                }
                .labelsHidden()
                .frame(width: 72)
                .disabled(engine.isRunning)

                configLabel(loc("Rnd QD"))
                Picker("", selection: $randomQD) {
                    ForEach([1, 2, 4, 8, 16, 32, 64, 128, 256, 512], id: \.self) {
                        Text("\($0)").tag($0)
                    }
                }
                .labelsHidden()
                .frame(width: 72)
                .disabled(engine.isRunning)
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

                configLabel(loc("Duration"))
                Picker("", selection: $duration) {
                    ForEach([0, 5, 10, 15, 30, 60], id: \.self) {
                        Text($0 == 0 ? loc("Unlimited") : "\($0)s").tag($0)
                    }
                }
                .labelsHidden()
                .frame(width: 96)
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
            resultHeader
            Divider()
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
