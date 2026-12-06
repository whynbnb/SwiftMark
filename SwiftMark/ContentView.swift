import SwiftUI

struct ContentView: View {
    @State private var selectedTab = 0
    @StateObject private var diskEngine = DiskBenchmarkEngine()
    @StateObject private var memEngine = MemoryBenchmarkEngine()

    private var isAnyRunning: Bool {
        diskEngine.isRunning || memEngine.isRunning
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $selectedTab) {
                Label("Disk", systemImage: "internaldrive").tag(0)
                Label("Memory", systemImage: "memorychip").tag(1)
            }
            .pickerStyle(.segmented)
            .disabled(isAnyRunning)
            .opacity(isAnyRunning ? 0.5 : 1)
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 12)

            ZStack {
                DiskMarkView(engine: diskEngine)
                    .opacity(selectedTab == 0 ? 1 : 0)
                MemoryMarkView(engine: memEngine)
                    .opacity(selectedTab == 1 ? 1 : 0)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
