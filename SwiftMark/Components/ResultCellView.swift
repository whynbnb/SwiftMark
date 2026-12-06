import SwiftUI

struct ResultCellView: View {
    let value: String
    let barFraction: CGFloat
    let isActive: Bool
    var detail: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color(nsColor: .controlBackgroundColor))

                    RoundedRectangle(cornerRadius: 3)
                        .fill(
                            isActive
                                ? Color.accentColor.opacity(0.55)
                                : Color.gray.opacity(0.2)
                        )
                        .frame(width: min(max(barFraction * geo.size.width, 0), geo.size.width))

                    if !isActive {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color.primary.opacity(0.06))
                    }
                }
            }
            .frame(height: 20)

            Text(value)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundColor(isActive ? .primary : .secondary)
                .lineLimit(1)

            if let detail {
                Text(detail)
                    .font(.system(size: 9, weight: .regular, design: .monospaced))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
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
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundColor(isActive ? .primary : .secondary)
                .frame(width: 108, alignment: .leading)

            ResultCellView(
                value: readResult != nil ? diskValueString(readResult!) : "---",
                barFraction: readResult != nil ? diskBarFraction(readResult!) : 0,
                isActive: isActive
            )
            .frame(maxWidth: .infinity)

            ResultCellView(
                value: writeResult != nil ? diskValueString(writeResult!) : "---",
                barFraction: writeResult != nil ? diskBarFraction(writeResult!) : 0,
                isActive: isActive
            )
            .frame(maxWidth: .infinity)
        }
        .padding(.vertical, 2)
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
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundColor(isActive ? .primary : .secondary)
                .frame(width: 108, alignment: .leading)

            ResultCellView(
                value: readResult != nil ? memValueString(readResult!) : "---",
                barFraction: readResult != nil ? memBarFraction(readResult!) : 0,
                isActive: isActive,
                detail: readResult != nil ? memDetailString(readResult!) : nil
            )
            .frame(maxWidth: .infinity)

            ResultCellView(
                value: writeResult != nil ? memValueString(writeResult!) : "---",
                barFraction: writeResult != nil ? memBarFraction(writeResult!) : 0,
                isActive: isActive,
                detail: writeResult != nil ? memDetailString(writeResult!) : nil
            )
            .frame(maxWidth: .infinity)
        }
        .padding(.vertical, 2)
    }

    private func memValueString(_ result: MemTestResult) -> String {
        let v = result.scores[operationType.rawValue] ?? 0
        return formatGBps(v)
    }

    private func memBarFraction(_ result: MemTestResult) -> CGFloat {
        let v = CGFloat(result.scores[operationType.rawValue] ?? 0)
        return v > 0.1 ? CGFloat(log10(Double(v) * 10.0)) / 5.0 : 0
    }

    private func memDetailString(_ result: MemTestResult) -> String? {
        guard let passes = result.passes[operationType.rawValue], passes > 0,
              let seconds = result.sampleSeconds[operationType.rawValue], seconds > 0 else {
            return nil
        }
        return String(format: "%d× · %.0f ms", passes, seconds * 1000)
    }
}
