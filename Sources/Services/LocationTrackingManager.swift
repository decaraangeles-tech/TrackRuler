import CoreLocation
import Foundation
import Observation
import UIKit

enum RecordingState: Equatable {
    case idle
    case recording
    case paused
    case autoPaused
}

@Observable
final class LocationTrackingManager {
    // MARK: - Public Observable State

    var authorizationStatus: CLAuthorizationStatus = .notDetermined
    var recordingState: RecordingState = .idle
    var activityMode: ActivityMode = .walking {
        didSet {
            filter.activityMode = activityMode
            locationManager.activityType = activityMode.clActivityType
        }
    }

    var filterConfig = GPSFilterConfig() {
        didSet {
            filter.config = filterConfig
        }
    }

    var points: [TrackPoint] = []
    var waypoints: [TrackWaypoint] = []
    var latestLocation: CLLocation?
    var currentAccuracy: Double?
    var currentSpeed: Double = 0
    var currentAltitude: Double = 0
    var totalDistance: Double = 0
    var elevationGain: Double = 0
    var elevationLoss: Double = 0
    var maxSpeed: Double = 0
    var elapsedDuration: TimeInterval = 0
    var movingDuration: TimeInterval = 0
    var lastFilterNote: String = ""
    var isSimulatedSession: Bool = false
    var recoveredTrip: RecoveredTrip?

    // MARK: - Private Infrastructure

    private let locationManager = CLLocationManager()
    private let delegateProxy = LocationDelegateProxy()
    private let filter: GPSFilter
    private let journal = ActiveTripJournal()

    private var tripID = UUID()
    private var tripStartDate: Date?
    private var activeSegmentStartDate: Date?
    private var accumulatedElapsed: TimeInterval = 0
    private var clockTimer: Timer?
    private var simulationTimer: Timer?
    private var simulationQueue: [CLLocation] = []
    private var simulationIndex: Int = 0

    // MARK: - Init

    init() {
        self.filter = GPSFilter(activityMode: .walking)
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
        delegateProxy.onError = { [weak self] error in
            DispatchQueue.main.async {
                self?.lastFilterNote = "定位信号弱：\(error.localizedDescription)"
            }
        }

        locationManager.delegate = delegateProxy
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = kCLDistanceFilterNone
        locationManager.activityType = activityMode.clActivityType
        locationManager.pausesLocationUpdatesAutomatically = false
        locationManager.showsBackgroundLocationIndicator = true

        if authorizationStatus == .authorizedWhenInUse || authorizationStatus == .authorizedAlways {
            locationManager.startUpdatingLocation()
        }

        // Check for crash-recovered active session
        recoveredTrip = journal.loadRecoveredTrip()
    }

    // MARK: - Permissions

    var hasLocationPermission: Bool {
        authorizationStatus == .authorizedWhenInUse || authorizationStatus == .authorizedAlways
    }

    var hasAlwaysPermission: Bool {
        authorizationStatus == .authorizedAlways
    }

    var permissionStatusText: String {
        switch authorizationStatus {
        case .authorizedAlways:
            return "锁屏后台定位已就绪"
        case .authorizedWhenInUse:
            return "锁屏记录可用 · 建议开启「始终允许」"
        case .denied, .restricted:
            return "定位权限未开启 · 点此去设置"
        case .notDetermined:
            return "点此授权定位权限"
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

    // MARK: - Recording Lifecycle

    func startRecording(simulated: Bool = false) {
        if !simulated && !hasLocationPermission {
            requestPermission()
            return
        }

        stopTimers()
        isSimulatedSession = simulated
        tripID = UUID()
        tripStartDate = Date()
        activeSegmentStartDate = Date()
        accumulatedElapsed = 0
        points = []
        waypoints = []
        totalDistance = 0
        elevationGain = 0
        elevationLoss = 0
        maxSpeed = 0
        currentSpeed = 0
        elapsedDuration = 0
        movingDuration = 0
        lastFilterNote = simulated ? "模拟轨迹测试中（可随时打点或停止保存）" : "正在搜星定位..."

        var activeConfig = filterConfig
        activeConfig.rejectStaleLocations = !simulated
        filter.config = activeConfig
        filter.reset(activityMode: activityMode)

        recordingState = .recording

        journal.begin(
            snapshot: ActiveTripSnapshot(
                id: tripID,
                startDate: tripStartDate ?? Date(),
                activityMode: activityMode,
                accumulatedElapsedBeforeResume: 0,
                elevationGain: 0,
                elevationLoss: 0,
                maxSpeed: 0,
                isSimulated: simulated
            )
        )

        if simulated {
            startSimulationDriver()
        } else {
            enableBackgroundLocationUpdates(true)
            locationManager.activityType = activityMode.clActivityType
            locationManager.desiredAccuracy = kCLLocationAccuracyBest
            locationManager.pausesLocationUpdatesAutomatically = false
            locationManager.startUpdatingLocation()
        }

        startClockTimer()
    }

    func pauseRecording() {
        guard recordingState == .recording || recordingState == .autoPaused else { return }
        if let resumeDate = activeSegmentStartDate {
            accumulatedElapsed += Date().timeIntervalSince(resumeDate)
            activeSegmentStartDate = nil
        }
        recordingState = .paused
        currentSpeed = 0
        filter.startNewSegment()
        simulationTimer?.invalidate()
        simulationTimer = nil
        persistJournalMeta()
    }

    func resumeRecording() {
        guard recordingState == .paused else { return }
        activeSegmentStartDate = Date()
        recordingState = .recording
        if isSimulatedSession {
            resumeSimulationDriver()
        } else {
            enableBackgroundLocationUpdates(true)
            locationManager.startUpdatingLocation()
        }
    }

    /// Stops recording and returns a ready-to-save TrackRecord if at least 2 points were recorded.
    func finishRecording(customTitle: String? = nil, notes: String = "") -> TrackRecord? {
        if let resumeDate = activeSegmentStartDate {
            accumulatedElapsed += Date().timeIntervalSince(resumeDate)
            activeSegmentStartDate = nil
        }

        stopTimers()
        enableBackgroundLocationUpdates(false)

        let capturedPoints = points
        let capturedWaypoints = waypoints
        let start = tripStartDate ?? capturedPoints.first?.timestamp ?? Date()
        let end = capturedPoints.last?.timestamp ?? Date()
        let finalElapsed = max(accumulatedElapsed, end.timeIntervalSince(start))
        let finalMoving = movingDuration > 0 ? movingDuration : finalElapsed
        let avgSpeed = finalMoving > 0.5 ? (totalDistance / finalMoving) : 0

        let defaultTitle: String = {
            let df = DateFormatter()
            df.locale = Locale(identifier: "zh_CN")
            df.dateFormat = "M月d日 HH:mm"
            let prefix = isSimulatedSession ? "模拟" : ""
            return "\(df.string(from: start)) \(prefix)\(activityMode.displayName)"
        }()

        let record: TrackRecord?
        if capturedPoints.count >= 2 {
            let trimmedTitle = (customTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            record = TrackRecord(
                id: tripID,
                title: trimmedTitle.isEmpty ? defaultTitle : trimmedTitle,
                notes: notes,
                activityMode: activityMode,
                startDate: start,
                endDate: end,
                totalDistance: totalDistance,
                movingDuration: finalMoving,
                elapsedDuration: finalElapsed,
                elevationGain: elevationGain,
                elevationLoss: elevationLoss,
                maxSpeed: maxSpeed,
                averageSpeed: avgSpeed,
                points: capturedPoints,
                waypoints: capturedWaypoints,
                isDemo: false
            )
        } else {
            record = nil
        }

        resetIdleState()
        journal.clear()
        return record
    }

    func discardRecording() {
        stopTimers()
        enableBackgroundLocationUpdates(false)
        resetIdleState()
        journal.clear()
    }

    // MARK: - Waypoint Dropping

    func addWaypoint(title: String, note: String, photoData: Data?) {
        let coord: CLLocationCoordinate2D?
        if let lastPt = points.last {
            coord = lastPt.coordinate
        } else if let latest = latestLocation {
            coord = latest.coordinate
        } else {
            coord = nil
        }
        guard let coordinate = coord else { return }

        var photoFileName: String?
        if let photoData {
            photoFileName = WaypointPhotoStore.saveImageData(photoData)
        }

        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let wp = TrackWaypoint(
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            title: cleanTitle.isEmpty ? "标记点 #\(waypoints.count + 1)" : cleanTitle,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines),
            timestamp: Date(),
            distanceOffset: totalDistance,
            photoFileName: photoFileName
        )
        waypoints.append(wp)
        journal.saveWaypoints(waypoints)
    }

    // MARK: - Crash Recovery

    func recoverUnfinishedTrip() -> TrackRecord? {
        guard let recovered = recoveredTrip else { return nil }
        let pts = recovered.points
        let start = recovered.snapshot.startDate
        let end = pts.last?.timestamp ?? Date()
        let dist = pts.last?.cumulativeDistance ?? 0

        var moving: TimeInterval = 0
        for i in 1..<pts.count where pts[i].segmentId == pts[i - 1].segmentId {
            let dt = pts[i].timestamp.timeIntervalSince(pts[i - 1].timestamp)
            if dt > 0 && dt < 300 {
                moving += dt
            }
        }
        let elapsed = max(recovered.snapshot.accumulatedElapsedBeforeResume, end.timeIntervalSince(start))
        let effectiveMoving = moving > 0 ? moving : elapsed
        let avgSpeed = effectiveMoving > 0.5 ? dist / effectiveMoving : 0

        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.dateFormat = "M月d日 HH:mm"

        let record = TrackRecord(
            id: recovered.snapshot.id,
            title: "\(df.string(from: start)) \(recovered.snapshot.activityMode.displayName)（已恢复）",
            notes: "从后台中断缓存自动恢复的轨迹记录。",
            activityMode: recovered.snapshot.activityMode,
            startDate: start,
            endDate: end,
            totalDistance: dist,
            movingDuration: effectiveMoving,
            elapsedDuration: elapsed,
            elevationGain: recovered.snapshot.elevationGain,
            elevationLoss: recovered.snapshot.elevationLoss,
            maxSpeed: recovered.snapshot.maxSpeed,
            averageSpeed: avgSpeed,
            points: pts,
            waypoints: recovered.waypoints,
            isDemo: false
        )

        journal.clear()
        recoveredTrip = nil
        return record
    }

    func dismissRecoveredTrip() {
        journal.clear()
        recoveredTrip = nil
    }

    // MARK: - Internal Location Handling

    private func handleAuthorizationChange(_ status: CLAuthorizationStatus) {
        authorizationStatus = status
        if status == .authorizedWhenInUse || status == .authorizedAlways {
            locationManager.startUpdatingLocation()
        }
    }

    private func handleIncomingLocations(_ locations: [CLLocation]) {
        guard let newest = locations.last else { return }
        if !isSimulatedSession {
            latestLocation = newest
            currentAccuracy = newest.horizontalAccuracy >= 0 ? newest.horizontalAccuracy : nil
        }

        guard !isSimulatedSession,
              recordingState == .recording || recordingState == .autoPaused else {
            return
        }

        for location in locations {
            ingestLocation(location)
        }
    }

    private func ingestLocation(_ location: CLLocation) {
        latestLocation = location
        currentAccuracy = location.horizontalAccuracy >= 0 ? location.horizontalAccuracy : nil

        let decision = filter.process(location: location)
        switch decision {
        case .accepted(let point, _, let gainDelta, let lossDelta):
            if recordingState == .autoPaused {
                recordingState = .recording
            }
            if let prev = points.last, prev.segmentId == point.segmentId {
                let dt = point.timestamp.timeIntervalSince(prev.timestamp)
                if dt > 0 && dt < 300 {
                    movingDuration += dt
                }
            }

            points.append(point)
            totalDistance = point.cumulativeDistance
            currentSpeed = point.speed
            currentAltitude = point.altitude
            maxSpeed = max(maxSpeed, point.speed)
            elevationGain += gainDelta
            elevationLoss += lossDelta
            lastFilterNote = "GPS 精度 ±\(Int(point.horizontalAccuracy))m · 已记录 \(points.count) 点"

            journal.appendPoint(point)
            if points.count % 5 == 0 {
                persistJournalMeta()
            }

        case .autoPaused:
            recordingState = .autoPaused
            currentSpeed = 0
            lastFilterNote = "检测到静止，已自动暂停"

        case .rejected(let reason):
            lastFilterNote = reason
        }
    }

    private func enableBackgroundLocationUpdates(_ enabled: Bool) {
        guard hasLocationPermission else { return }
        locationManager.allowsBackgroundLocationUpdates = enabled
        locationManager.showsBackgroundLocationIndicator = enabled
    }

    private func persistJournalMeta() {
        guard let start = tripStartDate else { return }
        let liveElapsed = accumulatedElapsed + (activeSegmentStartDate.map { Date().timeIntervalSince($0) } ?? 0)
        journal.saveMeta(
            ActiveTripSnapshot(
                id: tripID,
                startDate: start,
                activityMode: activityMode,
                accumulatedElapsedBeforeResume: liveElapsed,
                elevationGain: elevationGain,
                elevationLoss: elevationLoss,
                maxSpeed: maxSpeed,
                isSimulated: isSimulatedSession
            )
        )
    }

    // MARK: - Clock & Simulation Timers

    private func startClockTimer() {
        clockTimer?.invalidate()
        clockTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            if let resumeDate = self.activeSegmentStartDate,
               self.recordingState == .recording || self.recordingState == .autoPaused {
                self.elapsedDuration = self.accumulatedElapsed + Date().timeIntervalSince(resumeDate)
            }
        }
    }

    private func startSimulationDriver() {
        simulationQueue = DemoTrackFactory.simulationRoute(for: activityMode)
        simulationIndex = 0
        resumeSimulationDriver()
    }

    private func resumeSimulationDriver() {
        simulationTimer?.invalidate()
        simulationTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            guard self.recordingState == .recording || self.recordingState == .autoPaused else { return }
            guard self.simulationIndex < self.simulationQueue.count else {
                self.lastFilterNote = "模拟路线已到达终点，可点击停止保存"
                timer.invalidate()
                return
            }
            let loc = self.simulationQueue[self.simulationIndex]
            self.simulationIndex += 1
            self.ingestLocation(loc)
        }
    }

    private func stopTimers() {
        clockTimer?.invalidate()
        clockTimer = nil
        simulationTimer?.invalidate()
        simulationTimer = nil
    }

    private func resetIdleState() {
        recordingState = .idle
        isSimulatedSession = false
        points = []
        waypoints = []
        totalDistance = 0
        elevationGain = 0
        elevationLoss = 0
        maxSpeed = 0
        currentSpeed = 0
        elapsedDuration = 0
        movingDuration = 0
        tripStartDate = nil
        activeSegmentStartDate = nil
        accumulatedElapsed = 0
        lastFilterNote = ""
    }
}

// MARK: - Separate NSObject Delegate Proxy (Avoids @Observable + NSObject macro caveats)

private final class LocationDelegateProxy: NSObject, CLLocationManagerDelegate {
    var onAuthorizationChange: ((CLAuthorizationStatus) -> Void)?
    var onLocations: (([CLLocation]) -> Void)?
    var onError: ((Error) -> Void)?

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        onAuthorizationChange?(manager.authorizationStatus)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        onLocations?(locations)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        onError?(error)
    }
}
