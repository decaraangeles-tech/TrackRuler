import CoreLocation
import MapKit
import UIKit

enum PosterGenerator {
    @MainActor
    static func generatePoster(
        for record: TrackRecord,
        points: [TrackPoint],
        colorMode: RouteColorMode,
        mapStyle: MapStyleOption
    ) async -> UIImage? {
        guard points.count >= 2,
              let rect = RouteMath.boundingMapRect(for: points.map(\.coordinate)) else {
            return nil
        }

        let posterSize = CGSize(width: 1080, height: 1440)
        let mapSize = CGSize(width: 1080, height: 1040)

        let options = MKMapSnapshotter.Options()
        // Expand bounding rect cleanly for snapshot margins
        let padX = max(rect.size.width * 0.22, 450)
        let padY = max(rect.size.height * 0.25, 450)
        options.mapRect = rect.insetBy(dx: -padX, dy: -padY)
        options.size = mapSize
        options.traitCollection = UITraitCollection(displayScale: 2.0)

        switch mapStyle {
        case .standard:
            options.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .flat)
        case .satellite:
            options.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .flat)
        case .hybrid:
            options.preferredConfiguration = MKHybridMapConfiguration(elevationStyle: .flat)
        }

        let snapshotter = MKMapSnapshotter(options: options)
        let snapshot: MKMapSnapshotter.Snapshot
        do {
            snapshot = try await snapshotter.start()
        } catch {
            return nil
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: posterSize, format: format)

        return renderer.image { ctx in
            let cg = ctx.cgContext

            // 1. Background fill
            UIColor(red: 0.06, green: 0.09, blue: 0.15, alpha: 1.0).setFill()
            cg.fill(CGRect(origin: .zero, size: posterSize))

            // 2. Map snapshot
            snapshot.image.draw(in: CGRect(origin: .zero, size: mapSize))

            // 3. Draw route polyline onto snapshot
            let screenPts = points.map { snapshot.point(for: $0.coordinate) }
            cg.saveGState()
            cg.setLineCap(.round)
            cg.setLineJoin(.round)

            // Outer white halo
            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.92).cgColor)
            cg.setLineWidth(14)
            strokeSegments(points: points, screenPts: screenPts, in: cg)

            if colorMode == .speed {
                cg.setLineWidth(9)
                for i in 0..<(points.count - 1) where points[i].segmentId == points[i + 1].segmentId {
                    let c = RouteMath.speedColor(speed: points[i + 1].speed, for: record.activityMode)
                    cg.setStrokeColor(c.cgColor)
                    cg.beginPath()
                    cg.move(to: screenPts[i])
                    cg.addLine(to: screenPts[i + 1])
                    cg.strokePath()
                }
            } else {
                cg.setStrokeColor(record.activityMode.uiColor.cgColor)
                cg.setLineWidth(9)
                strokeSegments(points: points, screenPts: screenPts, in: cg)
            }

            // Start & End dots
            if let firstPt = screenPts.first {
                drawDot(at: firstPt, fill: UIColor(red: 0.06, green: 0.72, blue: 0.51, alpha: 1), in: cg)
            }
            if let lastPt = screenPts.last {
                drawDot(at: lastPt, fill: UIColor(red: 0.94, green: 0.27, blue: 0.27, alpha: 1), in: cg)
            }
            cg.restoreGState()

            // 4. Smooth dark transition gradient into bottom info panel
            let gradColors = [
                UIColor(red: 0.06, green: 0.09, blue: 0.15, alpha: 0.0).cgColor,
                UIColor(red: 0.06, green: 0.09, blue: 0.15, alpha: 0.95).cgColor,
                UIColor(red: 0.06, green: 0.09, blue: 0.15, alpha: 1.0).cgColor
            ] as CFArray
            if let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: gradColors,
                locations: [0.0, 0.78, 1.0]
            ) {
                cg.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: 0, y: 780),
                    end: CGPoint(x: 0, y: 1080),
                    options: []
                )
            }

            // 5. Typography & Stats Panel
            let marginX: CGFloat = 68

            // Mode badge pill
            let badgeText = "\(record.activityMode.displayName) · \(TrackFormatters.shortDateTime(record.startDate))"
            let badgeAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 28, weight: .semibold),
                .foregroundColor: UIColor(red: 0.45, green: 0.78, blue: 1.0, alpha: 1.0)
            ]
            NSAttributedString(string: badgeText, attributes: badgeAttrs)
                .draw(at: CGPoint(x: marginX, y: 985))

            // Title
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 48, weight: .bold),
                .foregroundColor: UIColor.white
            ]
            NSAttributedString(string: record.title, attributes: titleAttrs)
                .draw(in: CGRect(x: marginX, y: 1032, width: posterSize.width - marginX * 2, height: 64))

            // Giant Distance Hero
            let distStr = TrackFormatters.distance(record.totalDistance)
            let distAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedDigitSystemFont(ofSize: 88, weight: .heavy),
                .foregroundColor: UIColor.white
            ]
            NSAttributedString(string: distStr, attributes: distAttrs)
                .draw(at: CGPoint(x: marginX, y: 1110))

            // Divider
            UIColor.white.withAlphaComponent(0.14).setFill()
            cg.fill(CGRect(x: marginX, y: 1235, width: posterSize.width - marginX * 2, height: 2))

            // 3-Column Metrics Row
            let stats: [(String, String)] = [
                ("移动时长", TrackFormatters.duration(record.movingDuration)),
                (record.activityMode.speedMetricTitle, TrackFormatters.speedOrPace(speedMps: record.averageSpeed, mode: record.activityMode)),
                ("累计爬升", "+\(TrackFormatters.elevation(record.elevationGain))")
            ]

            let colWidth = (posterSize.width - marginX * 2) / 3.0
            for (idx, item) in stats.enumerated() {
                let x = marginX + CGFloat(idx) * colWidth
                let labelAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 24, weight: .medium),
                    .foregroundColor: UIColor.white.withAlphaComponent(0.6)
                ]
                let valueAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.monospacedDigitSystemFont(ofSize: 36, weight: .bold),
                    .foregroundColor: UIColor.white
                ]
                NSAttributedString(string: item.0, attributes: labelAttrs).draw(at: CGPoint(x: x, y: 1264))
                NSAttributedString(string: item.1, attributes: valueAttrs).draw(at: CGPoint(x: x, y: 1304))
            }

            // Footer watermark
            let brandAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 22, weight: .semibold),
                .foregroundColor: UIColor.white.withAlphaComponent(0.38)
            ]
            let brand = NSAttributedString(string: "迹尺 · TrackRuler", attributes: brandAttrs)
            let bSize = brand.size()
            brand.draw(at: CGPoint(x: posterSize.width - marginX - bSize.width, y: 1384))
        }
    }

    private static func strokeSegments(points: [TrackPoint], screenPts: [CGPoint], in cg: CGContext) {
        cg.beginPath()
        for i in 0..<points.count {
            if i == 0 || points[i].segmentId != points[i - 1].segmentId {
                cg.move(to: screenPts[i])
            } else {
                cg.addLine(to: screenPts[i])
            }
        }
        cg.strokePath()
    }

    private static func drawDot(at center: CGPoint, fill: UIColor, in cg: CGContext) {
        let outer = CGRect(x: center.x - 16, y: center.y - 16, width: 32, height: 32)
        UIColor.white.setFill()
        cg.fillEllipse(in: outer)
        let inner = outer.insetBy(dx: 5, dy: 5)
        fill.setFill()
        cg.fillEllipse(in: inner)
    }
}
