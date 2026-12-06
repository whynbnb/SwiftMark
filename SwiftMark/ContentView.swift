import SwiftUI

struct ContentView: View {
    @Environment(\.loc) private var loc

    @State private var selectedTab = 0
    @StateObject private var diskEngine = DiskBenchmarkEngine()
    @StateObject private var memEngine = MemoryBenchmarkEngine()

    private var isAnyRunning: Bool {
        diskEngine.isRunning || memEngine.isRunning
    }

    var body: some View {
        ZStack {
            DiskMarkView(engine: diskEngine)
                .opacity(selectedTab == 0 ? 1 : 0)
                .allowsHitTesting(selectedTab == 0)
            MemoryMarkView(engine: memEngine)
                .opacity(selectedTab == 1 ? 1 : 0)
                .allowsHitTesting(selectedTab == 1)
        }
        .frame(minWidth: 720, minHeight: 560)
        .background(Color(nsColor: .windowBackgroundColor))
        .toolbar {
            toolbarTabPicker
        }
    }

    @ToolbarContentBuilder
    private var toolbarTabPicker: some ToolbarContent {
        if #available(macOS 26.0, *) {
            ToolbarItem(placement: .principal) {
                tabPicker
                    .glassEffect(.regular.interactive(), in: .capsule)
            }
            .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .principal) {
                tabPicker
            }
        }
    }

    private var tabPicker: some View {
        Picker("", selection: $selectedTab) {
            Text(loc("Disk")).tag(0)
            Text(loc("Memory")).tag(1)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .disabled(isAnyRunning)
        .opacity(isAnyRunning ? 0.5 : 1)
    }
}
