import SwiftData
import SwiftUI

enum MainTab: Hashable {
    case record
    case history
    case footprint
}

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var allTracks: [TrackRecord]

    @State private var selectedTab: MainTab = .record
    @State private var tracker = LocationTrackingManager()
    @State private var openTrackIDInHistory: UUID?

    private let seededKey = "trackruler.hasSeededDemoTracks.v1"

    var body: some View {
        TabView(selection: $selectedTab) {
            RecordTabView(tracker: tracker) { savedRecord in
                openTrackIDInHistory = savedRecord.id
                selectedTab = .history
            }
            .tabItem {
                Label("记录", systemImage: "record.circle")
            }
            .tag(MainTab.record)

            HistoryTabView(highlightedTrackID: $openTrackIDInHistory)
                .tabItem {
                    Label("轨迹", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                }
                .tag(MainTab.history)

            FootprintTabView()
                .tabItem {
                    Label("足迹", systemImage: "map.fill")
                }
                .tag(MainTab.footprint)
        }
        .onAppear {
            seedDemoTracksIfNeeded()
        }
    }

    private func seedDemoTracksIfNeeded() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: seededKey), allTracks.isEmpty else { return }
        for demo in DemoTrackFactory.makeInitialDemoTracks() {
            modelContext.insert(demo)
        }
        try? modelContext.save()
        defaults.set(true, forKey: seededKey)
    }
}
