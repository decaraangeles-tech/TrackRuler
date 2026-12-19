import CoreLocation
import Foundation
import Observation
import SwiftData
import UIKit

enum DailyTrackingStatus: Equatable {
    case active
    case pausedByUser
    case needsPermission
    case simulating
}

@Observable
final class LocationTrackingManager {
    // MARK: - Observable State (Today's Live Automatic Footprint)

    var authorizationStatus: CLAuthorizationStatus = .notDetermined
    var autoDailyEnabled: Bool {
        didSet {
            UserDefaults.standard.set(autoDailyEnabled, forKey: Self.autoDailyPrefKey)
            syncTrackingEngineState()
        }
    }

    /// Configurable dwell duration in minutes (e.g. 3 / 5 / 10 / 15 / 30 min) before auto-logging a stay location.
    var dwellThresholdMinutes: Int {
        didSet {
            UserDefaults.standard.set(dwellThresholdMinutes, forKey: Self.dwellMinutesPrefKey)
        }
    }

    var filterConfig = GPSFilterConfig() {
        didSet {
            filter.config = filterConfig
        }
    }

    var currentDayKey: String = DayKeyHelper.key(for: Date())
    var todayPoints: [TrackPoint] = []
    var todayWaypoints: [TrackWaypoint] = []
    var todayPlaces: [PlaceVisit] = []

    var latestLocation: CLLocation?
    var currentAccuracy: Double?
    var currentSpeed: Double = 0
    var currentAltitude: Double = 0
    var currentPlaceName: String = "定位中..."
    var totalDistance: Double = 0
    var movingDuration: TimeInterval = 0
    var elevationGain: Double = 0
    var elevationLoss: Double = 0
    var maxSpeed: Double = 0
    var lastStatusNote: String = "已开启全天自动记录"
    var isSimulating: Bool = false

    var trackingStatus: DailyTrackingStatus {
        if isSimulating { return .simulating }
        if !hasLocationPermission { return .needsPermission }
        return autoDailyEnabled ? .active : .pausedByUser
    }

    // MARK: - Private Infrastructure

    private static let autoDailyPrefKey = "trackruler.autoDailyEnabled.v2"
    private static let dwellMinutesPrefKey = "trackruler.dwellThresholdMinutes.v3"

    private let locationManager = CLLocationManager()
    private let delegateProxy = LocationDelegateProxy()
    private let geocoder = CLGeocoder()
    private let filter = GPSFilter(activityMode: .daily)

    private var modelContext: ModelContext?
    private var todayRecord: TrackRecord?
    private var unsavedPointCounter: Int = 0
    private var lastGeocodeDate: Date = .distantPast
    private var lastGeocodeLocation: CLLocation?

    // Dwell detection using averaged high-precision GPS centroid
    private var dwellAnchorLocation: CLLocation?
    private var dwellSamples: [CLLocation] = []
    private var dwellStartDate: Date?
    private var dwellRecordedForAnchor: Bool = false

    // Simulation driver
    private var simulationTimer: Timer?
    private var simulationQueue: [CLLocation] = []
    private var simulationIndex: Int = 0

    // MARK: - Init

    init() {
        if UserDefaults.standard.object(forKey: Self.autoDailyPrefKey) == nil {
            self.autoDailyEnabled = true
            UserDefaults.standard.set(true, forKey: Self.autoDailyPrefKey)
        } else {
            self.autoDailyEnabled = UserDefaults.standard.bool(forKey: Self.autoDailyPrefKey)
        }

        let savedDwell = UserDefaults.standard.integer(forKey: Self.dwellMinutesPrefKey)
        self.dwellThresholdMinutes = savedDwell > 0 ? savedDwell : 5

        self.authorizationStatus = locationManager.authorizationStatus

        delegateProxy.onAuthorizationChange = { [weak self] status in
            DispatchQueue.main.async {
                self?.handleAuthorizationChange(status)
            }
        }
        delegateProxy.onLocations = { [weak self] locations in
            DispatchQueue.main.async {
                self?.handleIncomingLocations(locations)
            }
        }
        delegateProxy.onVisit = { [weak self] visit in
            DispatchQueue.main.async {
                self?.handleSystemVisit(visit)
            }
        }
        delegateProxy.onError = { [weak self] error in
            DispatchQueue.main.async {
                self?.lastStatusNote = "信号较弱：\(error.localizedDescription)"
            }
        }

        locationManager.delegate = delegateProxy
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = 5.0
        locationManager.activityType = .other
        locationManager.pausesLocationUpdatesAutomatically = false
        locationManager.showsBackgroundLocationIndicator = true

        NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.flushTodayRecordToStore()
        }

        NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.ensureDayRolloverIfNeeded()
        }
    }

    // MARK: - SwiftData Attachment & Automatic Daily Restore

    func attachModelContext(_ context: ModelContext) {
        guard modelContext == nil else {
            ensureDayRolloverIfNeeded()
            return
        }
        modelContext = context
        loadOrCreateTodayRecord(for: Date())
        syncTrackingEngineState()
    }

    // MARK: - Permissions

    var hasLocationPermission: Bool {
        authorizationStatus == .authorizedWhenInUse || authorizationStatus == .authorizedAlways
    }

    var hasAlwaysPermission: Bool {
        authorizationStatus == .authorizedAlways
    }

    var permissionBannerText: String {
        switch authorizationStatus {
        case .authorizedAlways:
            return autoDailyEnabled ? "自动记录中 · 锁屏与后台持续守护" : "已暂停自动记录"
        case .authorizedWhenInUse:
            return "建议点此开启「始终允许」，锁屏全天自动记录"
        case .denied, .restricted:
            return "定位未开启 · 点此前往设置"
        case .notDetermined:
            return "点此开启位置权限，自动记录每日足迹"
        @unknown default:
            return "检查定位权限"
        }
    }

    func requestPermission() {
        switch authorizationStatus {
        case .notDetermined:
            locationManager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse:
            locationManager.requestAlwaysAuthorization()
        case .denied, .restricted:
            openSystemSettings()
        case .authorizedAlways:
            break
        @unknown default:
            locationManager.requestWhenInUseAuthorization()
        }
    }

    func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    // MARK: - Add Waypoint (随手打点)

    func addWaypoint(title: String, note: String, photoData: Data?) {
        let coord = todayPoints.last?.coordinate ?? latestLocation?.coordinate
        guard let coordinate = coord else { return }

        var photoFileName: String?
        if let photoData {
            photoFileName = WaypointPhotoStore.saveImageData(photoData)
        }

        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let wp = TrackWaypoint(
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            title: cleanTitle.isEmpty ? "今日标记 #\(todayWaypoints.count + 1)" : cleanTitle,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            timestamp: Date(),
            distanceOffset: totalDistance,
            photoFileName: photoFileName
        )
        todayWaypoints.append(wp)
        flushTodayRecordToStore()
    }

    // MARK: - Indoor Simulation Mode (室内模拟今日自动出行)

    func startSimulation() {
        stopSimulation()
        ensureDayRolloverIfNeeded()
        isSimulating = true

        var simConfig = filterConfig
        simConfig.rejectStaleLocations = false
        filter.config = simConfig
        if todayPoints.isEmpty {
            filter.reset(activityMode: .daily)
        } else {
            filter.startNewSegment()
        }

        simulationQueue = DemoTrackFactory.simulationRoute(for: .daily)
        simulationIndex = 0
        lastStatusNote = "模拟今日出行中 · 自动绘制路线与识别地点"

        simulationTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            guard self.simulationIndex < self.simulationQueue.count else {
                self.recordSimulatedPlaceIfNeeded(name: "苏堤春晓 · 漫步终点", address: "西湖风景名胜区")
                self.stopSimulation()
                self.lastStatusNote = "模拟出行完成，已自动归入今日足迹"
                return
            }

            let loc = self.simulationQueue[self.simulationIndex]
            self.simulationIndex += 1
            self.ingestLocation(loc, isSimulated: true)

            if self.simulationIndex == 2 {
                self.recordSimulatedPlaceIfNeeded(name: "断桥残雪", address: "西湖区北山街")
            } else if self.simulationIndex == 65 {
                self.recordSimulatedPlaceIfNeeded(name: "孤山路咖啡角", address: "西湖区孤山路")
            }
        }
    }

    func stopSimulation() {
        simulationTimer?.invalidate()
        simulationTimer = nil
        if isSimulating {
            isSimulating = false
            var liveConfig = filterConfig
            liveConfig.rejectStaleLocations = true
            filter.config = liveConfig
            flushTodayRecordToStore()
            syncTrackingEngineState()
        }
    }

    // MARK: - Clear Today (Optional User Reset)

    func clearTodayTrack() {
        stopSimulation()
        todayPoints = []
        todayWaypoints = []
        todayPlaces = []
        totalDistance = 0
        movingDuration = 0
        elevationGain = 0
        elevationLoss = 0
        maxSpeed = 0
        currentSpeed = 0
        filter.reset(activityMode: .daily)
        if let record = todayRecord {
            record.totalDistance = 0
            record.movingDuration = 0
            record.elapsedDuration = 0
            record.elevationGain = 0
            record.elevationLoss = 0
            record.maxSpeed = 0
            record.averageSpeed = 0
            record.updatePoints([])
            record.updateWaypoints([])
            record.updatePlaces([])
            try? modelContext?.save()
        }
    }

    // MARK: - Internal Engine Control

    private func syncTrackingEngineState() {
        guard !isSimulating else { return }

        if hasLocationPermission && autoDailyEnabled {
            locationManager.allowsBackgroundLocationUpdates = true
            locationManager.showsBackgroundLocationIndicator = true
            locationManager.pausesLocationUpdatesAutomatically = false
            locationManager.desiredAccuracy = kCLLocationAccuracyBest
            locationManager.distanceFilter = 5.0
            locationManager.startUpdatingLocation()
            locationManager.startMonitoringSignificantLocationChanges()
            locationManager.startMonitoringVisits()
            lastStatusNote = "全天自动记录运行中 · 锁屏与后台自动追踪"
        } else {
            locationManager.allowsBackgroundLocationUpdates = false
            locationManager.showsBackgroundLocationIndicator = false
            locationManager.stopUpdatingLocation()
            locationManager.stopMonitoringSignificantLocationChanges()
            locationManager.stopMonitoringVisits()
            if hasLocationPermission {
                lastStatusNote = "自动记录已暂停"
            }
        }
    }

    private func handleAuthorizationChange(_ status: CLAuthorizationStatus) {
        authorizationStatus = status
        if status == .authorizedWhenInUse && autoDailyEnabled {
            // Gently prompt iOS upgrade to Always so overnight/background wakeups work seamlessly
            locationManager.requestAlwaysAuthorization()
        }
        syncTrackingEngineState()
    }

    private func handleIncomingLocations(_ locations: [CLLocation]) {
        guard let newest = locations.last else { return }
        if !isSimulating {
            latestLocation = newest
            currentAccuracy = newest.horizontalAccuracy >= 0 ? newest.horizontalAccuracy : nil
            refreshCurrentPlaceNameIfNeeded(for: newest)
        }

        guard !isSimulating, autoDailyEnabled, hasLocationPermission else { return }

        for loc in locations {
            ingestLocation(loc, isSimulated: false)
        }
    }

    private func ingestLocation(_ location: CLLocation, isSimulated: Bool) {
        let pointDayKey = DayKeyHelper.key(for: isSimulated ? Date() : location.timestamp)
        if pointDayKey != currentDayKey {
            flushTodayRecordToStore()
            loadOrCreateTodayRecord(for: isSimulated ? Date() : location.timestamp)
        }

        latestLocation = location
        currentAccuracy = location.horizontalAccuracy >= 0 ? location.horizontalAccuracy : nil

        if !isSimulated {
            checkDwellVisit(at: location)
        }

        let decision = filter.process(location: location)
        switch decision {
        case .accepted(let point, _, let gainDelta, let lossDelta):
            if let prev = todayPoints.last, prev.segmentId == point.segmentId {
                let dt = point.timestamp.timeIntervalSince(prev.timestamp)
                if dt > 0 && dt < 300 {
                    movingDuration += dt
                }
            }

            todayPoints.append(point)
            totalDistance = point.cumulativeDistance
            currentSpeed = point.speed
            currentAltitude = point.altitude
            maxSpeed = max(maxSpeed, point.speed)
            elevationGain += gainDelta
            elevationLoss += lossDelta
            lastStatusNote = isSimulated
                ? "模拟出行 · 已记录 \(todayPoints.count) 点"
                : "自动记录中 · 精度 ±\(Int(point.horizontalAccuracy))m · \(todayPoints.count) 点"

            unsavedPointCounter += 1
            if unsavedPointCounter >= 5 {
                flushTodayRecordToStore()
                unsavedPointCounter = 0
            }

        case .autoPaused:
            currentSpeed = 0
            lastStatusNote = "当前停留中 · 移动后自动继续记录"
            flushTodayRecordToStore()

        case .rejected:
            break
        }
    }

    // MARK: - Automatic Place Visit Detection (CLVisit + Dwell + Reverse Geocoding)

    private func handleSystemVisit(_ visit: CLVisit) {
        guard autoDailyEnabled, !isSimulating else { return }
        let arrival = (visit.arrivalDate == .distantPast) ? Date() : visit.arrivalDate
        let departure: Date? = (visit.departureDate == .distantFuture) ? nil : visit.departureDate

        // Ignore coarse Wi-Fi/cell CLVisit coordinates when we have a more accurate live GPS coordinate nearby
        var chosenCoord = visit.coordinate
        if visit.horizontalAccuracy > 65 {
            if let live = latestLocation, live.horizontalAccuracy >= 0, live.horizontalAccuracy <= 35 {
                let visitLoc = CLLocation(latitude: visit.coordinate.latitude, longitude: visit.coordinate.longitude)
                if live.distance(from: visitLoc) <= 250 {
                    chosenCoord = live.coordinate
                } else {
                    return
                }
            } else if visit.horizontalAccuracy > 150 {
                return
            }
        }

        let dayKey = DayKeyHelper.key(for: arrival)
        if dayKey != currentDayKey {
            ensureDayRolloverIfNeeded()
        }

        addOrUpdatePlaceVisit(
            coordinate: chosenCoord,
            arrivalDate: arrival,
            departureDate: departure
        )
    }

    private func checkDwellVisit(at location: CLLocation) {
        guard location.horizontalAccuracy >= 0 && location.horizontalAccuracy <= 45 else { return }

        guard let anchor = dwellAnchorLocation, let start = dwellStartDate else {
            dwellAnchorLocation = location
            dwellSamples = [location]
            dwellStartDate = location.timestamp
            dwellRecordedForAnchor = false
            return
        }

        let dist = location.distance(from: anchor)
        if dist <= 75 {
            // Collect accurate samples to compute a rock-solid centroid coordinate
            if location.horizontalAccuracy <= 30 {
                dwellSamples.append(location)
                if dwellSamples.count > 30 {
                    dwellSamples.removeFirst()
                }
            }
            let stayed = location.timestamp.timeIntervalSince(start)
            let requiredSeconds = TimeInterval(max(1, dwellThresholdMinutes) * 60)
            if stayed >= requiredSeconds && !dwellRecordedForAnchor {
                dwellRecordedForAnchor = true
                let bestCoord = computeDwellCentroid(fallback: anchor.coordinate)
                addOrUpdatePlaceVisit(
                    coordinate: bestCoord,
                    arrivalDate: start,
                    departureDate: nil
                )
            }
        } else {
            if dwellRecordedForAnchor, let idx = todayPlaces.indices.last, todayPlaces[idx].departureDate == nil {
                todayPlaces[idx].departureDate = location.timestamp
                flushTodayRecordToStore()
            }
            dwellAnchorLocation = location
            dwellSamples = [location]
            dwellStartDate = location.timestamp
            dwellRecordedForAnchor = false
        }
    }

    private func computeDwellCentroid(fallback: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        guard !dwellSamples.isEmpty else { return fallback }
        // Weight higher-precision GPS samples more strongly
        var sumLat = 0.0
        var sumLon = 0.0
        var sumWeight = 0.0
        for sample in dwellSamples {
            let acc = max(3.0, sample.horizontalAccuracy)
            let w = 1.0 / (acc * acc)
            sumLat += sample.coordinate.latitude * w
            sumLon += sample.coordinate.longitude * w
            sumWeight += w
        }
        guard sumWeight > 0 else { return fallback }
        return CLLocationCoordinate2D(latitude: sumLat / sumWeight, longitude: sumLon / sumWeight)
    }

    private func addOrUpdatePlaceVisit(
        coordinate: CLLocationCoordinate2D,
        arrivalDate: Date,
        departureDate: Date?
    ) {
        if let lastIdx = todayPlaces.indices.last {
            let dist = RouteMath.haversineDistance(from: todayPlaces[lastIdx].coordinate, to: coordinate)
            if dist < 100 {
                if let dep = departureDate {
                    todayPlaces[lastIdx].departureDate = dep
                    flushTodayRecordToStore()
                }
                return
            }
        }

        // Immediately seed with known live place name if available so it never stays generic
        let initialName = (currentPlaceName != "定位中..." && !currentPlaceName.isEmpty) ? currentPlaceName : "停留位置"
        let newVisit = PlaceVisit(
            name: initialName,
            address: String(format: "%.5f, %.5f", coordinate.latitude, coordinate.longitude),
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            arrivalDate: arrivalDate,
            departureDate: departureDate,
            distanceOffset: totalDistance
        )
        todayPlaces.append(newVisit)
        flushTodayRecordToStore()

        let visitID = newVisit.id
        let clLoc = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        // Use a dedicated CLGeocoder instance per place so it never gets canceled by live currentPlaceName lookups!
        let visitGeocoder = CLGeocoder()
        visitGeocoder.reverseGeocodeLocation(clLoc, preferredLocale: Locale(identifier: "zh_CN")) { [weak self] placemarks, _ in
            guard let self, let pm = placemarks?.first else { return }
            let placeName = Self.formatPlaceName(pm)
            let address = Self.formatPlaceAddress(pm)
            DispatchQueue.main.async {
                if let idx = self.todayPlaces.firstIndex(where: { $0.id == visitID }) {
                    self.todayPlaces[idx].name = placeName
                    self.todayPlaces[idx].address = address
                    self.flushTodayRecordToStore()
                }
            }
        }
    }

    private func recordSimulatedPlaceIfNeeded(name: String, address: String) {
        guard let pt = todayPoints.last else { return }
        if todayPlaces.contains(where: { $0.name == name }) { return }
        let visit = PlaceVisit(
            name: name,
            address: address,
            latitude: pt.latitude,
            longitude: pt.longitude,
            arrivalDate: pt.timestamp,
            departureDate: pt.timestamp.addingTimeInterval(15 * 60),
            distanceOffset: pt.cumulativeDistance
        )
        todayPlaces.append(visit)
        currentPlaceName = name
        flushTodayRecordToStore()
    }

    private func refreshCurrentPlaceNameIfNeeded(for location: CLLocation) {
        let elapsed = Date().timeIntervalSince(lastGeocodeDate)
        let moved = lastGeocodeLocation.map { location.distance(from: $0) } ?? 999
        guard elapsed > 45 || moved > 200 else { return }

        lastGeocodeDate = Date()
        lastGeocodeLocation = location
        geocoder.reverseGeocodeLocation(location, preferredLocale: Locale(identifier: "zh_CN")) { [weak self] placemarks, _ in
            guard let self, let pm = placemarks?.first else { return }
            let name = Self.formatPlaceName(pm)
            DispatchQueue.main.async {
                self.currentPlaceName = name
            }
        }
    }

    private static func formatPlaceName(_ pm: CLPlacemark) -> String {
        if let poi = pm.areasOfInterest?.first, !poi.isEmpty {
            return poi
        }
        if let name = pm.name, !name.isEmpty {
            return name
        }
        if let thoroughfare = pm.thoroughfare, !thoroughfare.isEmpty {
            return thoroughfare
        }
        return pm.subLocality ?? pm.locality ?? "当前位置"
    }

    private static func formatPlaceAddress(_ pm: CLPlacemark) -> String {
        let parts = [pm.locality, pm.subLocality, pm.thoroughfare, pm.subThoroughfare]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
        return parts.joined()
    }

    // MARK: - Daily Record Persistence & Midnight Rollover

    private func ensureDayRolloverIfNeeded() {
        let nowKey = DayKeyHelper.key(for: Date())
        if nowKey != currentDayKey {
            flushTodayRecordToStore()
            loadOrCreateTodayRecord(for: Date())
        }
    }

    private func loadOrCreateTodayRecord(for date: Date) {
        let key = DayKeyHelper.key(for: date)
        currentDayKey = key

        guard let context = modelContext else { return }

        let descriptor = FetchDescriptor<TrackRecord>(
            predicate: #Predicate<TrackRecord> { record in
                record.dayKey == key && record.isAutoDaily == true && record.isDemo == false
            },
            sortBy: [SortDescriptor(\.startDate, order: .reverse)]
        )

        if let existing = try? context.fetch(descriptor).first {
            todayRecord = existing
            todayPoints = existing.decodedPoints()
            todayWaypoints = existing.decodedWaypoints()
            todayPlaces = existing.decodedPlaces()
            totalDistance = existing.totalDistance
            movingDuration = existing.movingDuration
            elevationGain = existing.elevationGain
            elevationLoss = existing.elevationLoss
            maxSpeed = existing.maxSpeed
            filter.restore(from: todayPoints, activityMode: .daily)
            if !todayPoints.isEmpty {
                filter.startNewSegment()
            }
        } else {
            let newRecord = TrackRecord(
                title: "\(DayKeyHelper.shortMonthDay(for: date)) · 今日足迹",
                notes: "",
                activityMode: .daily,
                startDate: date,
                endDate: date,
                totalDistance: 0,
                movingDuration: 0,
                elapsedDuration: 0,
                elevationGain: 0,
                elevationLoss: 0,
                maxSpeed: 0,
                averageSpeed: 0,
                points: [],
                waypoints: [],
                places: [],
                isDemo: false,
                dayKey: key,
                isAutoDaily: true
            )
            context.insert(newRecord)
            try? context.save()

            todayRecord = newRecord
            todayPoints = []
            todayWaypoints = []
            todayPlaces = []
            totalDistance = 0
            movingDuration = 0
            elevationGain = 0
            elevationLoss = 0
            maxSpeed = 0
            filter.reset(activityMode: .daily)
        }
    }

    func flushTodayRecordToStore() {
        guard let record = todayRecord, let context = modelContext else { return }

        let start = todayPoints.first?.timestamp ?? record.startDate
        let end = todayPoints.last?.timestamp ?? Date()
        let elapsed = max(movingDuration, end.timeIntervalSince(start))
        let avgSpeed = movingDuration > 0.5 ? (totalDistance / movingDuration) : 0

        record.startDate = start
        record.endDate = end
        record.totalDistance = totalDistance
        record.movingDuration = movingDuration
        record.elapsedDuration = elapsed
        record.elevationGain = elevationGain
        record.elevationLoss = elevationLoss
        record.maxSpeed = maxSpeed
        record.averageSpeed = avgSpeed
        record.updatePoints(todayPoints)
        record.updateWaypoints(todayWaypoints)
        record.updatePlaces(todayPlaces)

        try? context.save()
    }
}

// MARK: - Separate NSObject Delegate Proxy

private final class LocationDelegateProxy: NSObject, CLLocationManagerDelegate {
    var onAuthorizationChange: ((CLAuthorizationStatus) -> Void)?
    var onLocations: (([CLLocation]) -> Void)?
    var onVisit: ((CLVisit) -> Void)?
    var onError: ((Error) -> Void)?

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        onAuthorizationChange?(manager.authorizationStatus)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        onLocations?(locations)
    }

    func locationManager(_ manager: CLLocationManager, didVisit visit: CLVisit) {
        onVisit?(visit)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        onError?(error)
    }
}
