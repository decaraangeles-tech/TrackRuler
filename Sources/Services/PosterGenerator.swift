import CoreLocation
import MapKit
import UIKit

enum PosterGenerator {
    @MainActor
    static func generatePoster(
        for record: TrackRecord,
        points: [TrackPoint],
        colorMode: RouteColorMode,
        routeUIColor: UIColor,
        mapStyle: MapStyleOption,
        showMapPOIs: Bool,
        isDark: Bool
    ) async -> UIImage? {
        let mappedCoords = points.map { ChinaCoordTransform.mapCoordinate(fromWGS84: $0.coordinate) }
        guard points.count >= 2,
              let rect = RouteMath.boundingMapRect(for: mappedCoords) else {
            return nil
        }

        let posterSize = CGSize(width: 1080, height: 1440)
        let mapSize = CGSize(width: 1080, height: 1020)

        let options = MKMapSnapshotter.Options()
        let padX = max(rect.size.width * 0.24, 450)
        let padY = max(rect.size.height * 0.26, 450)
        options.mapRect = rect.insetBy(dx: -padX, dy: -padY)
        options.size = mapSize
        options.traitCollection = UITraitCollection(traitsFrom: [
            UITraitCollection(displayScale: 2.0),
            UITraitCollection(userInterfaceStyle: isDark ? .dark : .light)
        ])

        let poiFilter: MKPointOfInterestFilter = showMapPOIs ? .includingAll : .excludingAll
        switch mapStyle {
        case .standard:
            let cfg = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
            cfg.pointOfInterestFilter = poiFilter
            options.preferredConfiguration = cfg
        case .satellite:
            options.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .flat)
        case .hybrid:
            let cfg = MKHybridMapConfiguration(elevationStyle: .flat)
            cfg.pointOfInterestFilter = poiFilter
            options.preferredConfiguration = cfg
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

        let bgColor = isDark
            ? UIColor(red: 0.075, green: 0.102, blue: 0.096, alpha: 1.0)
            : UIColor(red: 0.968, green: 0.978, blue: 0.968, alpha: 1.0)
        let primaryText = isDark
            ? UIColor(red: 0.94, green: 0.97, blue: 0.95, alpha: 1.0)
            : UIColor(red: 0.12, green: 0.20, blue: 0.18, alpha: 1.0)
        let secondaryText = isDark
            ? UIColor(red: 0.65, green: 0.75, blue: 0.72, alpha: 1.0)
            : UIColor(red: 0.42, green: 0.51, blue: 0.48, alpha: 1.0)
        let accentColor = routeUIColor

        return renderer.image { ctx in
            let cg = ctx.cgContext

            bgColor.setFill()
            cg.fill(CGRect(origin: .zero, size: posterSize))

            snapshot.image.draw(in: CGRect(origin: .zero, size: mapSize))

            let screenPts = mappedCoords.map { snapshot.point(for: $0) }
            cg.saveGState()
            cg.setLineCap(.round)
            cg.setLineJoin(.round)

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
                cg.setStrokeColor(accentColor.cgColor)
                cg.setLineWidth(9)
                strokeSegments(points: points, screenPts: screenPts, in: cg)
            }

            if let firstPt = screenPts.first {
                drawDot(at: firstPt, fill: accentColor, in: cg)
            }
            if let lastPt = screenPts.last {
                drawDot(at: lastPt, fill: UIColor(red: 0.92, green: 0.50, blue: 0.34, alpha: 1), in: cg)
            }
            cg.restoreGState()

            // Soft airy fade into bottom editorial card
            let gradColors = [
                bgColor.withAlphaComponent(0.0).cgColor,
                bgColor.withAlphaComponent(0.95).cgColor,
                bgColor.cgColor
            ] as CFArray
            if let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: gradColors,
                locations: [0.0, 0.78, 1.0]
            ) {
                cg.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: 0, y: 760),
                    end: CGPoint(x: 0, y: 1050),
                    options: []
                )
            }

            let marginX: CGFloat = 72
            let badgeText = "\(record.activityMode.displayName) · \(TrackFormatters.shortDateTime(record.startDate))"
            NSAttributedString(
                string: badgeText,
                attributes: [
                    .font: UIFont.systemFont(ofSize: 26, weight: .semibold),
                    .foregroundColor: accentColor
                ]
            ).draw(at: CGPoint(x: marginX, y: 970))

            NSAttributedString(
                string: record.title,
                attributes: [
                    .font: UIFont.systemFont(ofSize: 44, weight: .bold),
                    .foregroundColor: primaryText
                ]
            ).draw(in: CGRect(x: marginX, y: 1018, width: posterSize.width - marginX * 2, height: 60))

            NSAttributedString(
                string: TrackFormatters.distance(record.totalDistance),
                attributes: [
                    .font: UIFont.monospacedDigitSystemFont(ofSize: 84, weight: .heavy),
                    .foregroundColor: primaryText
                ]
            ).draw(at: CGPoint(x: marginX, y: 1094))

            secondaryText.withAlphaComponent(0.22).setFill()
            cg.fill(CGRect(x: marginX, y: 1222, width: posterSize.width - marginX * 2, height: 2))

            let placesCount = record.decodedPlaces().count
            let stats: [(String, String)] = [
                ("移动时长", TrackFormatters.duration(record.movingDuration)),
                (placesCount > 0 ? "停留地点" : record.activityMode.speedMetricTitle,
                 placesCount > 0 ? "\(placesCount) 处" : TrackFormatters.speedOrPace(speedMps: record.averageSpeed, mode: record.activityMode)),
                ("累计爬升", "+\(TrackFormatters.elevation(record.elevationGain))")
            ]

            let colWidth = (posterSize.width - marginX * 2) / 3.0
            for (idx, item) in stats.enumerated() {
                let x = marginX + CGFloat(idx) * colWidth
                NSAttributedString(
                    string: item.0,
                    attributes: [
                        .font: UIFont.systemFont(ofSize: 23, weight: .medium),
                        .foregroundColor: secondaryText
                    ]
                ).draw(at: CGPoint(x: x, y: 1252))
                NSAttributedString(
                    string: item.1,
                    attributes: [
                        .font: UIFont.monospacedDigitSystemFont(ofSize: 36, weight: .bold),
                        .foregroundColor: primaryText
                    ]
                ).draw(at: CGPoint(x: x, y: 1292))
            }

            let brand = NSAttributedString(
                string: "溜达记 · 每日足迹日记",
                attributes: [
                    .font: UIFont.systemFont(ofSize: 22, weight: .medium),
                    .foregroundColor: secondaryText.withAlphaComponent(0.75)
                ]
            )
            let bSize = brand.size()
            brand.draw(at: CGPoint(x: posterSize.width - marginX - bSize.width, y: 1380))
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
        let outer = CGRect(x: center.x - 15, y: center.y - 15, width: 30, height: 30)
        UIColor.white.setFill()
        cg.fillEllipse(in: outer)
        let inner = outer.insetBy(dx: 5, dy: 5)
        fill.setFill()
        cg.fillEllipse(in: inner)
    }
}
