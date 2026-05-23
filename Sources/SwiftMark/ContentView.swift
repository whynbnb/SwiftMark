import SwiftUI

struct ContentView: View {
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            DiskMarkView()
                .tabItem {
                    Label("Disk", systemImage: "internaldrive")
                }
                .tag(0)

            MemoryMarkView()
                .tabItem {
                    Label("Memory", systemImage: "memorychip")
                }
                .tag(1)
        }
    }
}
