import CoreLocation
import Foundation
import SwiftData

// MARK: - Track Point

struct TrackPoint: Codable, Hashable, Identifiable {
    let id: UUID
    let latitude: Double
    let longitude: Double
    let altitude: Double
    let timestamp: Date
    let speed: Double               // m/s (>= 0)
    let horizontalAccuracy: Double  // meters
    let cumulativeDistance: Double  // meters along route from start
    let segmentId: Int              // increments across pause / underground gaps

    init(
        id: UUID = UUID(),
        latitude: Double,
        longitude: Double,
        altitude: Double,
        timestamp: Date,
        speed: Double,
        horizontalAccuracy: Double,
        cumulativeDistance: Double,
        segmentId: Int = 0
    ) {
        self.id = id
        self.latitude = latitude
        self.longitude = longitude
        self.altitude = altitude
        self.timestamp = timestamp
        self.speed = max(0, speed)
        self.horizontalAccuracy = horizontalAccuracy
        self.cumulativeDistance = max(0, cumulativeDistance)
        self.segmentId = segmentId
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

// MARK: - Waypoint (途中打点标记)

struct TrackWaypoint: Codable, Hashable, Identifiable {
    let id: UUID
    let latitude: Double
    let longitude: Double
    var title: String
    var note: String
    let timestamp: Date
    let distanceOffset: Double
    var photoFileName: String?

    init(
        id: UUID = UUID(),
        latitude: Double,
        longitude: Double,
        title: String,
        note: String = "",
        timestamp: Date = Date(),
        distanceOffset: Double = 0,
        photoFileName: String? = nil
    ) {
        self.id = id
        self.latitude = latitude
        self.longitude = longitude
        self.title = title
        self.note = note
        self.timestamp = timestamp
        self.distanceOffset = distanceOffset
        self.photoFileName = photoFileName
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

// MARK: - Place Visit (每日自动识别的停留地点)

struct PlaceVisit: Codable, Hashable, Identifiable {
    let id: UUID
    var name: String
    var address: String
    let latitude: Double
    let longitude: Double
    let arrivalDate: Date
    var departureDate: Date?
    let distanceOffset: Double

    init(
        id: UUID = UUID(),
        name: String,
        address: String = "",
        latitude: Double,
        longitude: Double,
        arrivalDate: Date,
        departureDate: Date? = nil,
        distanceOffset: Double = 0
    ) {
        self.id = id
        self.name = name
        self.address = address
        self.latitude = latitude
        self.longitude = longitude
        self.arrivalDate = arrivalDate
        self.departureDate = departureDate
        self.distanceOffset = distanceOffset
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var dwellDuration: TimeInterval {
        let end = departureDate ?? Date()
        return max(0, end.timeIntervalSince(arrivalDate))
    }
}

// MARK: - Route Anchor (两点测距锚点)

struct RouteAnchor: Equatable, Hashable {
    let segmentIndex: Int
    let fraction: Double
    let latitude: Double
    let longitude: Double
    let cumulativeDistance: Double
    let altitude: Double
    let timestamp: Date
    let speed: Double

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

// MARK: - Segment Metrics (A->B 区间测距结果)

struct SegmentMetrics: Equatable {
    let startAnchor: RouteAnchor
    let endAnchor: RouteAnchor
    let alongTrackDistance: Double
    let straightLineDistance: Double
    let elapsedDuration: TimeInterval
    let movingDuration: TimeInterval
    let averageSpeed: Double
    let maxSpeed: Double
    let elevationGain: Double
    let elevationLoss: Double
}

// MARK: - Milestone Marker (里程碑气泡)

struct MilestoneMarker: Identifiable, Equatable {
    let id: Int
    let distanceMeters: Double
    let label: String
    let latitude: Double
    let longitude: Double

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

// MARK: - Map & Display Options

enum MapStyleOption: String, CaseIterable, Identifiable {
    case standard
    case satellite
    case hybrid

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .standard: return "标准"
        case .satellite: return "卫星"
        case .hybrid: return "混合"
        }
    }

    var systemImage: String {
        switch self {
        case .standard: return "map"
        case .satellite: return "globe.asia.australia.fill"
        case .hybrid: return "square.stack.3d.up.fill"
        }
    }
}

enum RouteColorMode: String, CaseIterable, Identifiable {
    case solid
    case speed

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .solid: return "清新纯色"
        case .speed: return "速度热力"
        }
    }
}

enum MilestoneInterval: Double, CaseIterable, Identifiable {
    case off = 0
    case halfKm = 500
    case oneKm = 1000
    case fiveKm = 5000

    var id: Double { rawValue }

    var displayName: String {
        switch self {
        case .off: return "关闭"
        case .halfKm: return "500m"
        case .oneKm: return "1km"
        case .fiveKm: return "5km"
        }
    }
}

// MARK: - SwiftData Persistent Model (Lightweight-migration safe!)

@Model
final class TrackRecord {
    var id: UUID
    var title: String
    var notes: String
    var activityModeRaw: String
    var startDate: Date
    var endDate: Date
    var totalDistance: Double
    var movingDuration: TimeInterval
    var elapsedDuration: TimeInterval
    var elevationGain: Double
    var elevationLoss: Double
    var maxSpeed: Double
    var averageSpeed: Double
    var pointCount: Int
    var pointsData: Data
    var waypointsData: Data
    var isDemo: Bool

    // V2.0 additions with inline defaults for seamless SwiftData lightweight migration
    var dayKey: String = ""
    var isAutoDaily: Bool = false
    var placesData: Data = Data()

    init(
        id: UUID = UUID(),
        title: String,
        notes: String = "",
        activityMode: ActivityMode,
        startDate: Date,
        endDate: Date,
        totalDistance: Double,
        movingDuration: TimeInterval,
        elapsedDuration: TimeInterval,
        elevationGain: Double,
        elevationLoss: Double,
        maxSpeed: Double,
        averageSpeed: Double,
        points: [TrackPoint],
        waypoints: [TrackWaypoint] = [],
        places: [PlaceVisit] = [],
        isDemo: Bool = false,
        dayKey: String = "",
        isAutoDaily: Bool = false
    ) {
        self.id = id
        self.title = title
        self.notes = notes
        self.activityModeRaw = activityMode.rawValue
        self.startDate = startDate
        self.endDate = endDate
        self.totalDistance = totalDistance
        self.movingDuration = movingDuration
        self.elapsedDuration = elapsedDuration
        self.elevationGain = elevationGain
        self.elevationLoss = elevationLoss
        self.maxSpeed = maxSpeed
        self.averageSpeed = averageSpeed
        self.pointCount = points.count
        self.pointsData = (try? JSONEncoder().encode(points)) ?? Data()
        self.waypointsData = (try? JSONEncoder().encode(waypoints)) ?? Data()
        self.placesData = (try? JSONEncoder().encode(places)) ?? Data()
        self.isDemo = isDemo
        self.dayKey = dayKey
        self.isAutoDaily = isAutoDaily
    }

    var activityMode: ActivityMode {
        get { ActivityMode(rawValue: activityModeRaw) ?? .daily }
        set { activityModeRaw = newValue.rawValue }
    }

    func decodedPoints() -> [TrackPoint] {
        guard !pointsData.isEmpty else { return [] }
        return (try? JSONDecoder().decode([TrackPoint].self, from: pointsData)) ?? []
    }

    func decodedWaypoints() -> [TrackWaypoint] {
        guard !waypointsData.isEmpty else { return [] }
        return (try? JSONDecoder().decode([TrackWaypoint].self, from: waypointsData)) ?? []
    }

    func decodedPlaces() -> [PlaceVisit] {
        guard !placesData.isEmpty else { return [] }
        return (try? JSONDecoder().decode([PlaceVisit].self, from: placesData)) ?? []
    }

    func updatePoints(_ points: [TrackPoint]) {
        self.pointCount = points.count
        self.pointsData = (try? JSONEncoder().encode(points)) ?? Data()
    }

    func updateWaypoints(_ waypoints: [TrackWaypoint]) {
        self.waypointsData = (try? JSONEncoder().encode(waypoints)) ?? Data()
    }

    func updatePlaces(_ places: [PlaceVisit]) {
        self.placesData = (try? JSONEncoder().encode(places)) ?? Data()
    }
}

// MARK: - Day Key Helper

enum DayKeyHelper {
    static func key(for date: Date = Date()) -> String {
        let df = DateFormatter()
        df.calendar = Calendar(identifier: .gregorian)
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: date)
    }

    static func friendlyDayTitle(for date: Date = Date()) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.dateFormat = "M月d日 · EEEE"
        return df.string(from: date)
    }

    static func shortMonthDay(for date: Date) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.dateFormat = "M月d日"
        return df.string(from: date)
    }
}
