import SwiftUI

struct ResultCellView: View {
    let value: String
    let barFraction: CGFloat
    let isActive: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Color.gray.opacity(0.15))
                    .frame(height: 24)

                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: isActive
                                ? [Color.green.opacity(0.8), Color.green.opacity(0.5)]
                                : [Color.gray.opacity(0.4), Color.gray.opacity(0.3)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(barFraction * 300, 0), height: 24)

                if !isActive {
                    Rectangle()
                        .fill(Color.white.opacity(0.3))
                        .frame(height: 24)
                }
            }
            .cornerRadius(2)

            Text(value)
                .font(.system(.body, design: .monospaced))
                .foregroundColor(isActive ? .primary : .secondary)
                .lineLimit(1)
        }
    }
}

struct DiskResultRowView: View {
    let label: String
    let readResult: DiskTestResult?
    let writeResult: DiskTestResult?
    let unitType: UnitType
    let isActive: Bool

    var body: some View {
        HStack(spacing: 0) {
            Text(label)
                .font(.system(.caption, design: .monospaced))
                .frame(width: 100, alignment: .leading)

            VStack(spacing: 2) {
                ResultCellView(
                    value: readResult != nil ? diskValueString(readResult!) : "---",
                    barFraction: readResult != nil ? diskBarFraction(readResult!) : 0,
                    isActive: isActive
                )
            }
            .frame(maxWidth: .infinity)

            VStack(spacing: 2) {
                ResultCellView(
                    value: writeResult != nil ? diskValueString(writeResult!) : "---",
                    barFraction: writeResult != nil ? diskBarFraction(writeResult!) : 0,
                    isActive: isActive
                )
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func diskValueString(_ result: DiskTestResult) -> String {
        switch unitType {
        case .mbps: return formatMBps(result.mbps)
        case .iops: return formatIOPS(result.iops, blockSize: result.blockSize)
        }
    }

    private func diskBarFraction(_ result: DiskTestResult) -> CGFloat {
        switch unitType {
        case .mbps:
            let v = CGFloat(result.mbps)
            return v > 0.1 ? CGFloat(log10(Double(v) * 10.0)) / 6.0 : 0
        case .iops:
            let v = CGFloat(result.iops)
            return v > 0.1 ? CGFloat(log10(Double(v) * 10.0)) / 7.0 : 0
        }
    }
}

struct MemResultRowView: View {
    let label: String
    let readResult: MemTestResult?
    let writeResult: MemTestResult?
    let operationType: MemOperationType
    let isActive: Bool

    var body: some View {
        HStack(spacing: 0) {
            Text(label)
                .font(.system(.caption, design: .monospaced))
                .frame(width: 100, alignment: .leading)

            VStack(spacing: 2) {
                ResultCellView(
                    value: readResult != nil ? memValueString(readResult!) : "---",
                    barFraction: readResult != nil ? memBarFraction(readResult!) : 0,
                    isActive: isActive
                )
            }
            .frame(maxWidth: .infinity)

            VStack(spacing: 2) {
                ResultCellView(
                    value: writeResult != nil ? memValueString(writeResult!) : "---",
                    barFraction: writeResult != nil ? memBarFraction(writeResult!) : 0,
                    isActive: isActive
                )
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func memValueString(_ result: MemTestResult) -> String {
        let v = result.scores[operationType.rawValue] ?? 0
        return formatGBps(v)
    }

    private func memBarFraction(_ result: MemTestResult) -> CGFloat {
        let v = CGFloat(result.scores[operationType.rawValue] ?? 0)
        return v > 0.1 ? CGFloat(log10(Double(v) * 10.0)) / 5.0 : 0
    }
}
