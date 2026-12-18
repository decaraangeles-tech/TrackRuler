import Foundation

struct ActiveTripSnapshot: Codable {
    var id: UUID
    var startDate: Date
    var activityMode: ActivityMode
    var accumulatedElapsedBeforeResume: TimeInterval
    var elevationGain: Double
    var elevationLoss: Double
    var maxSpeed: Double
    var isSimulated: Bool
}

struct RecoveredTrip {
    let snapshot: ActiveTripSnapshot
    let points: [TrackPoint]
    let waypoints: [TrackWaypoint]
}

/// Append-only crash-safe disk journal for in-progress trips so a background kill never loses data.
final class ActiveTripJournal {
    private let directoryURL: URL
    private let metaURL: URL
    private let pointsURL: URL
    private let waypointsURL: URL

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.directoryURL = appSupport
            .appendingPathComponent("TrackRuler", isDirectory: true)
            .appendingPathComponent("ActiveTrip", isDirectory: true)
        self.metaURL = directoryURL.appendingPathComponent("meta.json")
        self.pointsURL = directoryURL.appendingPathComponent("points.jsonl")
        self.waypointsURL = directoryURL.appendingPathComponent("waypoints.json")
        ensureDirectory()
    }

    private func ensureDirectory() {
        if !FileManager.default.fileExists(atPath: directoryURL.path) {
            try? FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        }
    }

    func begin(snapshot: ActiveTripSnapshot) {
        clear()
        ensureDirectory()
        saveMeta(snapshot)
        FileManager.default.createFile(atPath: pointsURL.path, contents: nil)
    }

    func saveMeta(_ snapshot: ActiveTripSnapshot) {
        ensureDirectory()
        if let data = try? JSONEncoder().encode(snapshot) {
            try? data.write(to: metaURL, options: .atomic)
        }
    }

    func appendPoint(_ point: TrackPoint) {
        ensureDirectory()
        guard let jsonData = try? JSONEncoder().encode(point),
              var line = String(data: jsonData, encoding: .utf8) else {
            return
        }
        line.append("\n")
        guard let lineData = line.data(using: .utf8) else { return }

        if !FileManager.default.fileExists(atPath: pointsURL.path) {
            FileManager.default.createFile(atPath: pointsURL.path, contents: lineData)
            return
        }

        if let handle = try? FileHandle(forWritingTo: pointsURL) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: lineData)
        }
    }

    func saveWaypoints(_ waypoints: [TrackWaypoint]) {
        ensureDirectory()
        if let data = try? JSONEncoder().encode(waypoints) {
            try? data.write(to: waypointsURL, options: .atomic)
        }
    }

    func loadRecoveredTrip() -> RecoveredTrip? {
        guard FileManager.default.fileExists(atPath: metaURL.path),
              let metaData = try? Data(contentsOf: metaURL),
              let snapshot = try? JSONDecoder().decode(ActiveTripSnapshot.self, from: metaData) else {
            return nil
        }

        var points: [TrackPoint] = []
        if let rawText = try? String(contentsOf: pointsURL, encoding: .utf8) {
            let decoder = JSONDecoder()
            for line in rawText.split(separator: "\n") {
                if let data = line.data(using: .utf8),
                   let pt = try? decoder.decode(TrackPoint.self, from: data) {
                    points.append(pt)
                }
            }
        }

        guard points.count >= 2 else {
            clear()
            return nil
        }

        var waypoints: [TrackWaypoint] = []
        if let wpData = try? Data(contentsOf: waypointsURL),
           let decoded = try? JSONDecoder().decode([TrackWaypoint].self, from: wpData) {
            waypoints = decoded
        }

        return RecoveredTrip(snapshot: snapshot, points: points, waypoints: waypoints)
    }

    func clear() {
        try? FileManager.default.removeItem(at: metaURL)
        try? FileManager.default.removeItem(at: pointsURL)
        try? FileManager.default.removeItem(at: waypointsURL)
    }
}
