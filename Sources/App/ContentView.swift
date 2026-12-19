import SwiftData
import SwiftUI

enum MainTab: Hashable {
    case today
    case diary
    case footprint
}

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var allTracks: [TrackRecord]

    @State private var themeManager = ThemeManager()
    @State private var selectedTab: MainTab = .today
    @State private var tracker = LocationTrackingManager()

    private let seededKey = "trackruler.hasSeededDemoTracks.v2"

    var body: some View {
        TabView(selection: $selectedTab) {
            RecordTabView(tracker: tracker)
                .tabItem {
                    Label("今日", systemImage: "sun.horizon.fill")
                }
                .tag(MainTab.today)

            HistoryTabView()
                .tabItem {
                    Label("日记", systemImage: "calendar")
                }
                .tag(MainTab.diary)

            FootprintTabView()
                .tabItem {
                    Label("足迹", systemImage: "map.fill")
                }
                .tag(MainTab.footprint)
        }
        .environment(themeManager)
        .tint(themeManager.accent)
        .preferredColorScheme(themeManager.appearanceMode.colorScheme)
        .onAppear {
            tracker.attachModelContext(modelContext)
            seedDemoTracksIfNeeded()
        }
    }

    private func seedDemoTracksIfNeeded() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: seededKey) else { return }
        let existingNonEmpty = allTracks.filter { $0.pointCount >= 2 }
        if existingNonEmpty.isEmpty {
            for demo in DemoTrackFactory.makeInitialDemoTracks() {
                modelContext.insert(demo)
            }
            try? modelContext.save()
        }
        defaults.set(true, forKey: seededKey)
    }
}
