import CoreLocation
import Foundation

struct GPSFilterConfig: Equatable {
    var maxHorizontalAccuracy: Double = 30.0
    var autoPauseEnabled: Bool = true
    var autoPauseIdleSeconds: TimeInterval = 12.0
    var elevationHysteresisMeters: Double = 3.0
    var rejectStaleLocations: Bool = true
}

enum GPSFilterDecision {
    case accepted(point: TrackPoint, deltaDistance: Double, gainDelta: Double, lossDelta: Double)
    case rejected(reason: String)
    case autoPaused
}

final class GPSFilter {
    var config: GPSFilterConfig
    var activityMode: ActivityMode

    private(set) var lastAcceptedPoint: TrackPoint?
    private(set) var cumulativeDistance: Double = 0
    private(set) var currentSegmentId: Int = 0
    private(set) var isAutoPaused: Bool = false

    private var lastMovementDate: Date?
    private var recentSpeeds: [Double] = []
    private var smoothedAltitude: Double?
    private var elevationReference: Double?

    init(activityMode: ActivityMode = .daily, config: GPSFilterConfig = GPSFilterConfig()) {
        self.activityMode = activityMode
        self.config = config
    }

    func reset(activityMode: ActivityMode) {
        self.activityMode = activityMode
        self.lastAcceptedPoint = nil
        self.cumulativeDistance = 0
        self.currentSegmentId = 0
        self.isAutoPaused = false
        self.lastMovementDate = nil
        self.recentSpeeds.removeAll()
        self.smoothedAltitude = nil
        self.elevationReference = nil
    }

    func restore(from points: [TrackPoint], activityMode: ActivityMode) {
        reset(activityMode: activityMode)
        guard let last = points.last else { return }
        self.lastAcceptedPoint = last
        self.cumulativeDistance = last.cumulativeDistance
        self.currentSegmentId = last.segmentId
        self.lastMovementDate = last.timestamp
        self.smoothedAltitude = last.altitude
        self.elevationReference = last.altitude
    }

    func startNewSegment() {
        currentSegmentId += 1
        lastMovementDate = nil
        recentSpeeds.removeAll()
    }

    func process(location: CLLocation) -> GPSFilterDecision {
        // 1. Accuracy check (slightly relaxed for indoor/outdoor daily background tracking)
        let allowedAccuracy = (activityMode == .daily)
            ? max(config.maxHorizontalAccuracy, 40.0)
            : config.maxHorizontalAccuracy
        guard location.horizontalAccuracy >= 0,
              location.horizontalAccuracy <= allowedAccuracy else {
            return .rejected(reason: "室内弱信号已过滤 (±\(Int(location.horizontalAccuracy))m)")
        }

        // 2. Reject stale startup coordinates
        if config.rejectStaleLocations {
            let age = abs(location.timestamp.timeIntervalSinceNow)
            if age > 20.0 {
                return .rejected(reason: "过期缓存定位")
            }
        }

        // 3. First point establishes origin
        guard let previous = lastAcceptedPoint else {
            let initialSpeed = max(0, location.speed)
            let altitude = location.verticalAccuracy >= 0 ? location.altitude : 0
            smoothedAltitude = altitude
            elevationReference = altitude
            lastMovementDate = location.timestamp

            let point = TrackPoint(
                latitude: location.coordinate.latitude,
                longitude: location.coordinate.longitude,
                altitude: altitude,
                timestamp: location.timestamp,
                speed: initialSpeed,
                horizontalAccuracy: location.horizontalAccuracy,
                cumulativeDistance: 0,
                segmentId: currentSegmentId
            )
            lastAcceptedPoint = point
            return .accepted(point: point, deltaDistance: 0, gainDelta: 0, lossDelta: 0)
        }

        // 4. Require monotonically increasing timestamp
        let dt = location.timestamp.timeIntervalSince(previous.timestamp)
        guard dt > 0.25 else {
            return .rejected(reason: "采样间隔过短")
        }

        // 5. Compute Haversine displacement
        let deltaDistance = RouteMath.haversineDistance(
            from: previous.coordinate,
            to: location.coordinate
        )

        // 6. Reject GPS teleport spikes
        let impliedSpeed = deltaDistance / dt
        if impliedSpeed > activityMode.maxPlausibleSpeed {
            return .rejected(reason: "异常跳点已过滤")
        }

        // 7. Split segment cleanly across long indoor/subway gaps (> 5 minutes)
        if activityMode == .daily && dt > 300 {
            currentSegmentId += 1
            recentSpeeds.removeAll()
        }

        // 8. Dynamic anti-drift threshold (prevents indoor spiderweb jitter!)
        let accuracyFactor = (activityMode == .daily) ? 0.65 : 0.45
        let dynamicThreshold = max(activityMode.minStepMeters, location.horizontalAccuracy * accuracyFactor)
        let sensorSpeed = location.speed >= 0 ? location.speed : impliedSpeed

        if deltaDistance < dynamicThreshold && sensorSpeed < activityMode.autoPauseSpeedThreshold {
            if config.autoPauseEnabled,
               let lastMove = lastMovementDate,
               location.timestamp.timeIntervalSince(lastMove) >= config.autoPauseIdleSeconds {
                if !isAutoPaused {
                    isAutoPaused = true
                    recentSpeeds.removeAll()
                    return .autoPaused
                }
            }
            return .rejected(reason: "静止防漂移过滤")
        }

        // 9. Resuming movement
        if isAutoPaused {
            isAutoPaused = false
        }

        // 10. Smooth speed (rolling 3-sample average)
        let rawSpeed = (location.speed >= 0 && location.speed <= activityMode.maxPlausibleSpeed)
            ? location.speed
            : impliedSpeed
        recentSpeeds.append(rawSpeed)
        if recentSpeeds.count > 3 {
            recentSpeeds.removeFirst()
        }
        let smoothedSpeed = recentSpeeds.reduce(0, +) / Double(recentSpeeds.count)

        // 11. Smooth altitude (EMA) + hysteresis
        var gainDelta: Double = 0
        var lossDelta: Double = 0
        let currentAltitude: Double

        if location.verticalAccuracy >= 0 && location.verticalAccuracy <= 30 {
            if let prevAlt = smoothedAltitude {
                currentAltitude = prevAlt + 0.25 * (location.altitude - prevAlt)
            } else {
                currentAltitude = location.altitude
            }
            smoothedAltitude = currentAltitude

            if let ref = elevationReference {
                let diff = currentAltitude - ref
                if diff >= config.elevationHysteresisMeters {
                    gainDelta = diff
                    elevationReference = currentAltitude
                } else if diff <= -config.elevationHysteresisMeters {
                    lossDelta = -diff
                    elevationReference = currentAltitude
                }
            } else {
                elevationReference = currentAltitude
            }
        } else {
            currentAltitude = smoothedAltitude ?? previous.altitude
        }

        // 12. Accumulate distance (don't count straight jump across a >1500m underground/gap split)
        let isLongUnconnectedGap = (previous.segmentId != currentSegmentId && deltaDistance > 1500)
        let appliedDelta = isLongUnconnectedGap ? 0 : deltaDistance
        cumulativeDistance += appliedDelta
        lastMovementDate = location.timestamp

        let acceptedPoint = TrackPoint(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            altitude: currentAltitude,
            timestamp: location.timestamp,
            speed: smoothedSpeed,
            horizontalAccuracy: location.horizontalAccuracy,
            cumulativeDistance: cumulativeDistance,
            segmentId: currentSegmentId
        )
        lastAcceptedPoint = acceptedPoint

        return .accepted(
            point: acceptedPoint,
            deltaDistance: appliedDelta,
            gainDelta: gainDelta,
            lossDelta: lossDelta
        )
    }
}
