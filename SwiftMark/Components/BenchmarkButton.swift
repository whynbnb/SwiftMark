import SwiftUI

struct BenchmarkButton: View {
    @Environment(\.loc) private var loc

    let title: String
    let isActive: Bool
    let isRunning: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(isRunning && isActive ? loc("Stop") : title)
                .font(.system(size: 11, weight: .semibold, design: .default))
                .foregroundColor(buttonForeground)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(buttonBackground)
                .clipShape(RoundedRectangle(cornerRadius: 5))
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .strokeBorder(buttonBorder, lineWidth: 0.5)
                )
        }
        .buttonStyle(.plain)
        .disabled(isRunning && !isActive)
        .opacity(isRunning && !isActive ? 0.45 : 1)
    }

    private var buttonForeground: Color {
        if isRunning && isActive { return .white }
        if isActive { return .white }
        return .primary
    }

    private var buttonBackground: some View {
        Group {
            if isRunning && isActive {
                LinearGradient(
                    colors: [Color.red.opacity(0.9), Color.red.opacity(0.7)],
                    startPoint: .top, endPoint: .bottom
                )
            } else if isActive {
                LinearGradient(
                    colors: [Color.accentColor.opacity(0.9), Color.accentColor.opacity(0.7)],
                    startPoint: .top, endPoint: .bottom
                )
            } else {
                Color(nsColor: .controlBackgroundColor)
            }
        }
    }

    private var buttonBorder: Color {
        if isRunning && isActive { return Color.red.opacity(0.6) }
        if isActive { return Color.accentColor.opacity(0.4) }
        return Color(nsColor: .separatorColor).opacity(0.5)
    }
}
