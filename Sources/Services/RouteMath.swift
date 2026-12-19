import CoreLocation
import Foundation
import MapKit
import UIKit

enum RouteMath {
    private static let earthRadiusMeters: Double = 6_371_008.8

    // MARK: - Haversine Sphere Distance

    static func haversineDistance(
        from c1: CLLocationCoordinate2D,
        to c2: CLLocationCoordinate2D
    ) -> Double {
        let lat1 = c1.latitude * .pi / 180.0
        let lat2 = c2.latitude * .pi / 180.0
        let dLat = (c2.latitude - c1.latitude) * .pi / 180.0
        let dLon = (c2.longitude - c1.longitude) * .pi / 180.0

        let sinHalfLat = sin(dLat / 2.0)
        let sinHalfLon = sin(dLon / 2.0)
        let a = sinHalfLat * sinHalfLat + cos(lat1) * cos(lat2) * sinHalfLon * sinHalfLon
        let clamped = min(1.0, max(0.0, a))
        let c = 2.0 * atan2(sqrt(clamped), sqrt(1.0 - clamped))
        return earthRadiusMeters * c
    }

    // MARK: - Anchor Interpolation by Cumulative Distance

    static func anchor(atDistance targetDistance: Double, in points: [TrackPoint]) -> RouteAnchor? {
        guard !points.isEmpty else { return nil }
        if points.count == 1 {
            return makeAnchor(segmentIndex: 0, fraction: 0, from: points[0], to: points[0])
        }

        let clamped = min(max(0, targetDistance), points.last!.cumulativeDistance)

        if clamped <= points.first!.cumulativeDistance {
            return makeAnchor(segmentIndex: 0, fraction: 0, from: points[0], to: points[1])
        }
        if clamped >= points.last!.cumulativeDistance {
            let lastIdx = points.count - 2
            return makeAnchor(segmentIndex: lastIdx, fraction: 1.0, from: points[lastIdx], to: points[lastIdx + 1])
        }

        // Binary search for segment [low, low + 1] containing clamped distance
        var low = 0
        var high = points.count - 1
        while low + 1 < high {
            let mid = (low + high) / 2
            if points[mid].cumulativeDistance <= clamped {
                low = mid
            } else {
                high = mid
            }
        }

        let p0 = points[low]
        let p1 = points[low + 1]
        let span = p1.cumulativeDistance - p0.cumulativeDistance
        let fraction = span > 1e-6 ? min(1, max(0, (clamped - p0.cumulativeDistance) / span)) : 0
        return makeAnchor(segmentIndex: low, fraction: fraction, from: p0, to: p1)
    }

    // MARK: - Smart Screen-Space Snap-to-Polyline Projection

    static func closestAnchor(
        toScreenPoint tapPoint: CGPoint,
        in points: [TrackPoint],
        converter: (CLLocationCoordinate2D) -> CGPoint,
        maxHitRadius: CGFloat = 46.0
    ) -> RouteAnchor? {
        guard points.count >= 2 else { return nil }

        var bestDistSq = CGFloat.greatestFiniteMagnitude
        var bestSegIndex = 0
        var bestFraction: Double = 0

        var prevScreen = converter(points[0].coordinate)

        for i in 0..<(points.count - 1) {
            let currScreen = converter(points[i + 1].coordinate)
            let dx = currScreen.x - prevScreen.x
            let dy = currScreen.y - prevScreen.y
            let lenSq = dx * dx + dy * dy

            let t: CGFloat
            if lenSq > 1e-6 {
                let proj = ((tapPoint.x - prevScreen.x) * dx + (tapPoint.y - prevScreen.y) * dy) / lenSq
                t = min(1, max(0, proj))
            } else {
                t = 0
            }

            let projX = prevScreen.x + t * dx
            let projY = prevScreen.y + t * dy
            let distSq = (tapPoint.x - projX) * (tapPoint.x - projX) + (tapPoint.y - projY) * (tapPoint.y - projY)

            if distSq < bestDistSq {
                bestDistSq = distSq
                bestSegIndex = i
                bestFraction = Double(t)
            }

            prevScreen = currScreen
        }

        guard bestDistSq <= maxHitRadius * maxHitRadius else { return nil }
        return makeAnchor(
            segmentIndex: bestSegIndex,
            fraction: bestFraction,
            from: points[bestSegIndex],
            to: points[bestSegIndex + 1]
        )
    }

    // MARK: - Closest Anchor by Geographic Coordinate (for Dragging Pins)

    static func closestAnchor(
        toCoordinate target: CLLocationCoordinate2D,
        in points: [TrackPoint]
    ) -> RouteAnchor? {
        guard points.count >= 2 else { return nil }

        let targetMP = MKMapPoint(target)
        var bestDistSq = Double.greatestFiniteMagnitude
        var bestSegIndex = 0
        var bestFraction: Double = 0

        var prevMP = MKMapPoint(points[0].coordinate)
        for i in 0..<(points.count - 1) {
            let currMP = MKMapPoint(points[i + 1].coordinate)
            let dx = currMP.x - prevMP.x
            let dy = currMP.y - prevMP.y
            let lenSq = dx * dx + dy * dy

            let t: Double
            if lenSq > 1e-6 {
                let proj = ((targetMP.x - prevMP.x) * dx + (targetMP.y - prevMP.y) * dy) / lenSq
                t = min(1.0, max(0.0, proj))
            } else {
                t = 0
            }

            let projX = prevMP.x + t * dx
            let projY = prevMP.y + t * dy
            let distSq = (targetMP.x - projX) * (targetMP.x - projX) + (targetMP.y - projY) * (targetMP.y - projY)

            if distSq < bestDistSq {
                bestDistSq = distSq
                bestSegIndex = i
                bestFraction = t
            }
            prevMP = currMP
        }

        return makeAnchor(
            segmentIndex: bestSegIndex,
            fraction: bestFraction,
            from: points[bestSegIndex],
            to: points[bestSegIndex + 1]
        )
    }

    // MARK: - Compute A -> B Segment Metrics

    static func computeSegmentMetrics(
        points: [TrackPoint],
        anchorA: RouteAnchor,
        anchorB: RouteAnchor
    ) -> SegmentMetrics? {
        guard points.count >= 2 else { return nil }

        let start: RouteAnchor
        let end: RouteAnchor
        if anchorA.cumulativeDistance <= anchorB.cumulativeDistance {
            start = anchorA
            end = anchorB
        } else {
            start = anchorB
            end = anchorA
        }

        let alongTrackDistance = max(0, end.cumulativeDistance - start.cumulativeDistance)
        let straightLineDistance = haversineDistance(from: start.coordinate, to: end.coordinate)
        let elapsedDuration = max(0, end.timestamp.timeIntervalSince(start.timestamp))

        // Build ordered slice of interpolated points between start and end
        var slicePoints: [(altitude: Double, speed: Double, timestamp: Date, segmentId: Int)] = []
        let startSegId = points[min(start.segmentIndex, points.count - 1)].segmentId
        slicePoints.append((start.altitude, start.speed, start.timestamp, startSegId))

        let firstInterior = start.segmentIndex + 1
        let lastInterior = end.segmentIndex
        if firstInterior <= lastInterior {
            for idx in firstInterior...min(lastInterior, points.count - 1) {
                let p = points[idx]
                slicePoints.append((p.altitude, p.speed, p.timestamp, p.segmentId))
            }
        }

        let endSegId = points[min(end.segmentIndex + 1, points.count - 1)].segmentId
        slicePoints.append((end.altitude, end.speed, end.timestamp, endSegId))

        // Moving duration (exclude pause gaps where segmentId changes), max speed, elevation gain/loss
        var movingDuration: TimeInterval = 0
        var maxSpeed: Double = max(start.speed, end.speed)
        var gain: Double = 0
        var loss: Double = 0
        var altRef = slicePoints[0].altitude
        let hysteresis: Double = 2.0

        for i in 1..<slicePoints.count {
            let prev = slicePoints[i - 1]
            let curr = slicePoints[i]
            maxSpeed = max(maxSpeed, curr.speed)

            if prev.segmentId == curr.segmentId {
                let dt = curr.timestamp.timeIntervalSince(prev.timestamp)
                if dt > 0 && dt < 300 {
                    movingDuration += dt
                }
            }

            let altDiff = curr.altitude - altRef
            if altDiff >= hysteresis {
                gain += altDiff
                altRef = curr.altitude
            } else if altDiff <= -hysteresis {
                loss += -altDiff
                altRef = curr.altitude
            }
        }

        if movingDuration <= 0 {
            movingDuration = elapsedDuration
        }

        let effectiveDuration = movingDuration > 0 ? movingDuration : elapsedDuration
        let avgSpeed = effectiveDuration > 0.1 ? (alongTrackDistance / effectiveDuration) : 0

        return SegmentMetrics(
            startAnchor: start,
            endAnchor: end,
            alongTrackDistance: alongTrackDistance,
            straightLineDistance: straightLineDistance,
            elapsedDuration: elapsedDuration,
            movingDuration: movingDuration,
            averageSpeed: avgSpeed,
            maxSpeed: maxSpeed,
            elevationGain: gain,
            elevationLoss: loss
        )
    }

    // MARK: - Extract Coordinates for Highlighted A->B Sub-Path

    static func segmentCoordinates(
        points: [TrackPoint],
        from anchorA: RouteAnchor,
        to anchorB: RouteAnchor
    ) -> [CLLocationCoordinate2D] {
        guard points.count >= 2 else { return [] }
        let start = anchorA.cumulativeDistance <= anchorB.cumulativeDistance ? anchorA : anchorB
        let end = anchorA.cumulativeDistance <= anchorB.cumulativeDistance ? anchorB : anchorA

        var coords: [CLLocationCoordinate2D] = [start.coordinate]
        let firstInterior = start.segmentIndex + 1
        let lastInterior = end.segmentIndex
        if firstInterior <= lastInterior {
            for idx in firstInterior...min(lastInterior, points.count - 1) {
                coords.append(points[idx].coordinate)
            }
        }
        coords.append(end.coordinate)
        return coords
    }

    // MARK: - Milestones (每 500m / 1km / 5km 节点)

    static func milestones(
        for points: [TrackPoint],
        intervalMeters: Double
    ) -> [MilestoneMarker] {
        guard intervalMeters > 0, let total = points.last?.cumulativeDistance, total >= intervalMeters else {
            return []
        }

        var markers: [MilestoneMarker] = []
        var step = 1
        var target = intervalMeters
        // Cap markers at 120 to avoid map clutter on very long drives
        let maxMarkers = 120

        while target < total - 15 && markers.count < maxMarkers {
            if let anchor = anchor(atDistance: target, in: points) {
                let label: String
                if intervalMeters >= 1000 {
                    label = "\(Int(round(target / 1000.0)))km"
                } else {
                    let km = target / 1000.0
                    label = km >= 1.0 ? String(format: "%.1fkm", km) : "\(Int(target))m"
                }
                markers.append(
                    MilestoneMarker(
                        id: step,
                        distanceMeters: target,
                        label: label,
                        latitude: anchor.latitude,
                        longitude: anchor.longitude
                    )
                )
            }
            step += 1
            target = Double(step) * intervalMeters
        }
        return markers
    }

    // MARK: - Speed Gradient Color (Green -> Yellow -> Red)

    static func speedColor(speed: Double, for mode: ActivityMode) -> UIColor {
        let bounds = mode.speedGradientBounds
        let span = max(0.1, bounds.high - bounds.low)
        let normalized = min(1.0, max(0.0, (speed - bounds.low) / span))

        // 0.0 -> Emerald Green (#10B981)
        // 0.5 -> Vibrant Amber (#F59E0B)
        // 1.0 -> Vivid Red (#EF4444)
        let r: CGFloat
        let g: CGFloat
        let b: CGFloat

        if normalized < 0.5 {
            let t = CGFloat(normalized / 0.5)
            r = lerp(0.063, 0.961, t)
            g = lerp(0.725, 0.620, t)
            b = lerp(0.506, 0.043, t)
        } else {
            let t = CGFloat((normalized - 0.5) / 0.5)
            r = lerp(0.961, 0.937, t)
            g = lerp(0.620, 0.267, t)
            b = lerp(0.043, 0.267, t)
        }

        return UIColor(red: r, green: g, blue: b, alpha: 1.0)
    }

    // MARK: - Bounding MapRect

    static func boundingMapRect(for coordinates: [CLLocationCoordinate2D]) -> MKMapRect? {
        guard let first = coordinates.first else { return nil }
        var minX = MKMapPoint(first).x
        var maxX = minX
        var minY = MKMapPoint(first).y
        var maxY = minY

        for coord in coordinates.dropFirst() {
            let mp = MKMapPoint(coord)
            minX = min(minX, mp.x)
            maxX = max(maxX, mp.x)
            minY = min(minY, mp.y)
            maxY = max(maxY, mp.y)
        }

        let width = max(maxX - minX, 1200)
        let height = max(maxY - minY, 1200)
        return MKMapRect(x: minX, y: minY, width: width, height: height)
    }

    // MARK: - Private Helpers

    private static func makeAnchor(
        segmentIndex: Int,
        fraction: Double,
        from p0: TrackPoint,
        to p1: TrackPoint
    ) -> RouteAnchor {
        let t = min(1.0, max(0.0, fraction))
        let lat = p0.latitude + (p1.latitude - p0.latitude) * t
        let lon = p0.longitude + (p1.longitude - p0.longitude) * t
        let dist = p0.cumulativeDistance + (p1.cumulativeDistance - p0.cumulativeDistance) * t
        let alt = p0.altitude + (p1.altitude - p0.altitude) * t
        let spd = p0.speed + (p1.speed - p0.speed) * t
        let dt = p1.timestamp.timeIntervalSince(p0.timestamp)
        let time = p0.timestamp.addingTimeInterval(dt * t)

        return RouteAnchor(
            segmentIndex: segmentIndex,
            fraction: t,
            latitude: lat,
            longitude: lon,
            cumulativeDistance: dist,
            altitude: alt,
            timestamp: time,
            speed: spd
        )
    }

    private static func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
        a + (b - a) * t
    }
}

// MARK: - Display Formatters

enum TrackFormatters {
    static func distance(_ meters: Double) -> String {
        if meters >= 1000 {
            return String(format: "%.2f km", meters / 1000.0)
        }
        return "\(Int(round(meters))) m"
    }

    static func distanceDetailed(_ meters: Double) -> String {
        let roundedMeters = Int(round(meters))
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        let mStr = formatter.string(from: NSNumber(value: roundedMeters)) ?? "\(roundedMeters)"
        if meters >= 1000 {
            return String(format: "%.2f km (%@ m)", meters / 1000.0, mStr)
        }
        return "\(mStr) m"
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(round(seconds)))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    static func speedOrPace(speedMps: Double, mode: ActivityMode) -> String {
        if mode.usesPace {
            return pace(speedMps: speedMps)
        } else {
            return speedKmh(speedMps: speedMps)
        }
    }

    static func speedKmh(speedMps: Double) -> String {
        let kmh = max(0, speedMps * 3.6)
        return String(format: "%.1f km/h", kmh)
    }

    static func pace(speedMps: Double) -> String {
        guard speedMps >= 0.15 else { return "--'--\"/km" }
        let secPerKm = 1000.0 / speedMps
        if secPerKm > 5999 { return "--'--\"/km" }
        let total = Int(round(secPerKm))
        let min = total / 60
        let sec = total % 60
        return String(format: "%d'%02d\"/km", min, sec)
    }

    static func elevation(_ meters: Double) -> String {
        "\(Int(round(meters))) m"
    }

    static func shortDateTime(_ date: Date) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.dateFormat = "yyyy/MM/dd HH:mm"
        return df.string(from: date)
    }

    static func timeOnly(_ date: Date) -> String {
        let df = DateFormatter()
        df.dateFormat = "HH:mm:ss"
        return df.string(from: date)
    }

    static func hourMinute(_ date: Date) -> String {
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        return df.string(from: date)
    }

    static func dwellSummary(_ seconds: TimeInterval) -> String {
        let mins = max(1, Int(round(seconds / 60.0)))
        if mins >= 60 {
            let h = mins / 60
            let m = mins % 60
            return m > 0 ? "\(h)小时\(m)分" : "\(h)小时"
        }
        return "\(mins)分钟"
    }
}
