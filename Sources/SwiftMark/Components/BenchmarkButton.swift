import SwiftUI

struct BenchmarkButton: View {
    let title: String
    let isActive: Bool
    let isRunning: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(isRunning && isActive ? "Stop" : title)
                .font(.system(.callout, design: .default, weight: .semibold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 4)
                        .fill(
                            LinearGradient(
                                colors: isRunning && isActive
                                    ? [Color.red.opacity(0.8), Color.red.opacity(0.6)]
                                    : [Color.green.opacity(0.85), Color.green.opacity(0.6)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                )
        }
        .buttonStyle(.plain)
        .disabled(isRunning && !isActive)
    }
}
