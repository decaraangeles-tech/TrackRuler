import CoreLocation
import Foundation

enum DemoTrackFactory {

    static func makeInitialDemoTracks() -> [TrackRecord] {
        [
            makeWestLakeRunTrack(),
            makeBinjiangCyclingTrack()
        ]
    }

    /// Demo 1: Hangzhou West Lake loop run (~10 km) with realistic speed variations, bridge climbs, and 3 waypoints.
    static func makeWestLakeRunTrack() -> TrackRecord {
        let anchors: [(lat: Double, lon: Double, alt: Double, speed: Double)] = [
            (30.2588, 120.1516, 14.0, 2.7), // 断桥残雪
            (30.2577, 120.1469, 16.5, 2.9), // 白堤东
            (30.2564, 120.1415, 17.0, 3.0), // 锦带桥
            (30.2548, 120.1364, 15.5, 2.8), // 平湖秋月
            (30.2528, 120.1328, 22.0, 2.4), // 孤山路缓坡
            (30.2504, 120.1306, 18.0, 2.9), // 西泠桥
            (30.2465, 120.1322, 14.5, 3.2), // 北山街/苏堤北口
            (30.2412, 120.1345, 19.0, 3.1), // 跨虹桥
            (30.2358, 120.1360, 21.5, 2.8), // 压堤桥
            (30.2305, 120.1372, 16.0, 3.3), // 望山桥
            (30.2261, 120.1388, 15.0, 3.0), // 苏堤南口/花港观鱼
            (30.2248, 120.1446, 26.0, 2.3), // 雷峰塔前缓坡
            (30.2275, 120.1502, 20.0, 2.7), // 长桥公园
            (30.2336, 120.1558, 15.5, 3.1), // 南山路柳浪闻莺
            (30.2409, 120.1586, 14.0, 3.4), // 涌金门
            (30.2485, 120.1602, 13.5, 3.6), // 湖滨步行街冲刺段
            (30.2548, 120.1574, 14.0, 3.2), // 少年宫广场
            (30.2586, 120.1519, 14.5, 2.8)  // 回到断桥
        ]

        let startDate = Date().addingTimeInterval(-86400 * 2 + 3600 * 7)
        let (points, stats) = buildSmoothPoints(anchors: anchors, subdivisions: 16, startDate: startDate)

        let wp1 = anchorWaypoint(points: points, fraction: 0.01, title: "断桥残雪起点", note: "清晨微风，体感舒适，开启环湖慢跑。")
        let wp2 = anchorWaypoint(points: points, fraction: 0.48, title: "苏堤望山桥", note: "湖面视野开阔，在此补水 200ml。")
        let wp3 = anchorWaypoint(points: points, fraction: 0.78, title: "湖滨公园加速段", note: "最后 2 公里提速测试配速。")

        return TrackRecord(
            title: "西湖环湖晨跑（示例）",
            notes: "演示轨迹：可点击下方「两点测距」体验在路线上任选 A/B 两点查看区间距离与配速。",
            activityMode: .running,
            startDate: points.first?.timestamp ?? startDate,
            endDate: points.last?.timestamp ?? startDate,
            totalDistance: stats.distance,
            movingDuration: stats.duration,
            elapsedDuration: stats.duration,
            elevationGain: stats.gain,
            elevationLoss: stats.loss,
            maxSpeed: stats.maxSpeed,
            averageSpeed: stats.duration > 0 ? stats.distance / stats.duration : 0,
            points: points,
            waypoints: [wp1, wp2, wp3],
            isDemo: true
        )
    }

    /// Demo 2: Shanghai Pudong Binjiang Greenway cycling (~14 km).
    static func makeBinjiangCyclingTrack() -> TrackRecord {
        let anchors: [(lat: Double, lon: Double, alt: Double, speed: Double)] = [
            (31.2398, 121.4975, 8.0, 5.2),  // 陆家嘴滨江
            (31.2335, 121.5018, 9.0, 6.4),  // 东昌路滨江
            (31.2254, 121.5046, 11.5, 7.2), // 艺仓美术馆
            (31.2172, 121.5015, 10.0, 7.8), // 南浦大桥滨江段
            (31.2095, 121.4958, 13.0, 8.5), // 世博滨江绿道
            (31.2022, 121.4876, 15.5, 6.8), // 世博文化公园坡道
            (31.1938, 121.4810, 9.5, 7.6),  // 后滩湿地公园
            (31.1846, 121.4772, 8.5, 8.9),  // 前滩友城公园顺风高速段
            (31.1748, 121.4756, 12.0, 7.2), // 前滩休闲公园折返
            (31.1852, 121.4784, 9.0, 6.9),  // 返程绿道
            (31.1950, 121.4825, 10.5, 6.2), // 后滩返程
            (31.2038, 121.4892, 14.0, 5.8), // 世博园返程
            (31.2124, 121.4976, 11.0, 6.6)  // 抵达终点驿站
        ]

        let startDate = Date().addingTimeInterval(-86400 * 5 + 3600 * 16)
        let (points, stats) = buildSmoothPoints(anchors: anchors, subdivisions: 20, startDate: startDate)

        let wp1 = anchorWaypoint(points: points, fraction: 0.25, title: "艺仓美术馆驿站", note: "滨江骑行道宽敞平整，几乎无红绿灯。")
        let wp2 = anchorWaypoint(points: points, fraction: 0.65, title: "前滩休闲公园折返点", note: "江风凉爽，休息拍照后开始返程。")

        return TrackRecord(
            title: "浦东滨江绿道骑行（示例）",
            notes: "演示轨迹：可切换「速度热力」观察顺风高速段与缓坡减速段。",
            activityMode: .cycling,
            startDate: points.first?.timestamp ?? startDate,
            endDate: points.last?.timestamp ?? startDate,
            totalDistance: stats.distance,
            movingDuration: stats.duration,
            elapsedDuration: stats.duration,
            elevationGain: stats.gain,
            elevationLoss: stats.loss,
            maxSpeed: stats.maxSpeed,
            averageSpeed: stats.duration > 0 ? stats.distance / stats.duration : 0,
            points: points,
            waypoints: [wp1, wp2],
            isDemo: true
        )
    }

    /// Realistic live simulation coordinates for indoor testing on the Record tab.
    static func simulationRoute(for mode: ActivityMode) -> [CLLocation] {
        let baseAnchors: [(lat: Double, lon: Double, alt: Double, speedFactor: Double)] = [
            (30.2588, 120.1516, 14.0, 0.85),
            (30.2579, 120.1482, 16.0, 1.00),
            (30.2566, 120.1436, 18.5, 1.15),
            (30.2550, 120.1386, 17.0, 0.95),
            (30.2529, 120.1342, 22.0, 0.78),
            (30.2500, 120.1318, 18.0, 1.10),
            (30.2458, 120.1332, 15.0, 1.25),
            (30.2412, 120.1350, 19.0, 1.05),
            (30.2368, 120.1364, 16.5, 0.92),
            (30.2320, 120.1376, 15.0, 1.20)
        ]

        let baseSpeed: Double
        switch mode {
        case .walking: baseSpeed = 1.45
        case .running: baseSpeed = 3.1
        case .cycling: baseSpeed = 6.8
        case .driving: baseSpeed = 14.5
        }

        var result: [CLLocation] = []
        let subdivisions = 14
        var simulatedTime = Date()

        for i in 0..<(baseAnchors.count - 1) {
            let a = baseAnchors[i]
            let b = baseAnchors[i + 1]
            let steps = (i == baseAnchors.count - 2) ? subdivisions : subdivisions - 1
            for s in 0...steps {
                let t = Double(s) / Double(subdivisions)
                let wave = sin(t * .pi) * 0.00018
                let lat = a.lat + (b.lat - a.lat) * t + wave
                let lon = a.lon + (b.lon - a.lon) * t - wave * 0.6
                let alt = a.alt + (b.alt - a.alt) * t + sin(Double(i * subdivisions + s) * 0.35) * 1.2
                let spd = max(0.5, baseSpeed * (a.speedFactor + (b.speedFactor - a.speedFactor) * t))

                if let prev = result.last {
                    let dist = RouteMath.haversineDistance(
                        from: prev.coordinate,
                        to: CLLocationCoordinate2D(latitude: lat, longitude: lon)
                    )
                    simulatedTime = simulatedTime.addingTimeInterval(max(1.0, dist / spd))
                }

                let loc = CLLocation(
                    coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                    altitude: alt,
                    horizontalAccuracy: 5.0,
                    verticalAccuracy: 4.0,
                    course: 0,
                    speed: spd,
                    timestamp: simulatedTime
                )
                result.append(loc)
            }
        }
        return result
    }

    // MARK: - Private Builder

    private struct BuiltStats {
        let distance: Double
        let duration: TimeInterval
        let gain: Double
        let loss: Double
        let maxSpeed: Double
    }

    private static func buildSmoothPoints(
        anchors: [(lat: Double, lon: Double, alt: Double, speed: Double)],
        subdivisions: Int,
        startDate: Date
    ) -> ([TrackPoint], BuiltStats) {
        var points: [TrackPoint] = []
        var cumDist: Double = 0
        var currentTime = startDate
        var gain: Double = 0
        var loss: Double = 0
        var maxSpd: Double = 0
        var altRef = anchors[0].alt

        for i in 0..<(anchors.count - 1) {
            let a = anchors[i]
            let b = anchors[i + 1]
            let maxStep = (i == anchors.count - 2) ? subdivisions : subdivisions - 1

            for step in 0...maxStep {
                let t = Double(step) / Double(subdivisions)
                // Gentle lateral curve to feel natural on map
                let curve = sin(t * .pi) * 0.00022 * (i % 2 == 0 ? 1 : -1)
                let lat = a.lat + (b.lat - a.lat) * t + curve
                let lon = a.lon + (b.lon - a.lon) * t + curve * 0.5
                let alt = a.alt + (b.alt - a.alt) * t + sin(Double(points.count) * 0.25) * 0.9
                let spd = max(0.5, a.speed + (b.speed - a.speed) * t + sin(Double(points.count) * 0.4) * 0.18)

                if let prev = points.last {
                    let d = RouteMath.haversineDistance(
                        from: prev.coordinate,
                        to: CLLocationCoordinate2D(latitude: lat, longitude: lon)
                    )
                    cumDist += d
                    let dt = max(1.0, d / spd)
                    currentTime = currentTime.addingTimeInterval(dt)
                }

                let diff = alt - altRef
                if diff >= 2.0 {
                    gain += diff
                    altRef = alt
                } else if diff <= -2.0 {
                    loss += -diff
                    altRef = alt
                }

                maxSpd = max(maxSpd, spd)

                points.append(
                    TrackPoint(
                        latitude: lat,
                        longitude: lon,
                        altitude: alt,
                        timestamp: currentTime,
                        speed: spd,
                        horizontalAccuracy: 5.0,
                        cumulativeDistance: cumDist,
                        segmentId: 0
                    )
                )
            }
        }

        let duration = max(1, (points.last?.timestamp.timeIntervalSince(startDate)) ?? 1)
        return (points, BuiltStats(distance: cumDist, duration: duration, gain: gain, loss: loss, maxSpeed: maxSpd))
    }

    private static func anchorWaypoint(
        points: [TrackPoint],
        fraction: Double,
        title: String,
        note: String
    ) -> TrackWaypoint {
        let idx = min(max(0, Int(Double(points.count - 1) * fraction)), max(0, points.count - 1))
        let pt = points[idx]
        return TrackWaypoint(
            latitude: pt.latitude,
            longitude: pt.longitude,
            title: title,
            note: note,
            timestamp: pt.timestamp,
            distanceOffset: pt.cumulativeDistance
        )
    }
}
