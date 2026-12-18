import SwiftData
import SwiftUI

@main
struct TrackRulerApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(for: TrackRecord.self)
    }
}
