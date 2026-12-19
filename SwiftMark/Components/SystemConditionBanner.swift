import Combine
import SwiftUI

/// Warns when the system is in a state that makes benchmark numbers
/// unrepresentative (Low Power Mode or thermal throttling).
struct SystemConditionBanner: View {
    @Environment(\.loc) private var loc
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var thermalState = ProcessInfo.processInfo.thermalState

    private var message: String? {
        if lowPower {
            return loc("Low Power Mode is on. Results may be lower than normal.")
        }
        switch thermalState {
        case .serious, .critical:
            return loc("The system is thermally throttled. Results may be lower than normal.")
        default:
            return nil
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if let message {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(message)
                        .font(.caption)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.orange)
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.12))
            }
        }
        .onAppear(perform: refresh)
        .onReceive(
            NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)
                .receive(on: RunLoop.main)
        ) { _ in
            refresh()
        }
        .onReceive(
            NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)
                .receive(on: RunLoop.main)
        ) { _ in
            refresh()
        }
    }

    private func refresh() {
        lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        thermalState = ProcessInfo.processInfo.thermalState
    }
}
