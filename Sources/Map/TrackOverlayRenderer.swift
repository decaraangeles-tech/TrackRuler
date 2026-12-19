import CoreLocation
import MapKit
import UIKit

// MARK: - Single Track Custom Overlay

final class TrackRouteOverlay: NSObject, MKOverlay {
    let points: [TrackPoint]
    let activityMode: ActivityMode
    let colorMode: RouteColorMode
    let customRouteColor: UIColor
    let anchorA: RouteAnchor?
    let anchorB: RouteAnchor?
    let boundingMapRect: MKMapRect
    let coordinate: CLLocationCoordinate2D

    init(
        points: [TrackPoint],
        activityMode: ActivityMode,
        colorMode: RouteColorMode,
        customRouteColor: UIColor,
        anchorA: RouteAnchor?,
        anchorB: RouteAnchor?
    ) {
        self.points = points
        self.activityMode = activityMode
        self.colorMode = colorMode
        self.customRouteColor = customRouteColor
        self.anchorA = anchorA
        self.anchorB = anchorB

        let coords = points.map(\.coordinate)
        if let rect = RouteMath.boundingMapRect(for: coords) {
            // Expand bounding rect slightly so thick casing strokes never clip at edges
            let insetX = -max(rect.size.width * 0.12, 600)
            let insetY = -max(rect.size.height * 0.12, 600)
            self.boundingMapRect = rect.insetBy(dx: insetX, dy: insetY)
            self.coordinate = MKMapPoint(x: rect.midX, y: rect.midY).coordinate
        } else {
            self.boundingMapRect = MKMapRect.world
            self.coordinate = CLLocationCoordinate2D(latitude: 30.25, longitude: 120.15)
        }
        super.init()
    }
}

final class TrackRouteOverlayRenderer: MKOverlayRenderer {
    private let routeOverlay: TrackRouteOverlay

    init(routeOverlay: TrackRouteOverlay) {
        self.routeOverlay = routeOverlay
        super.init(overlay: routeOverlay)
    }

    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        let points = routeOverlay.points
        guard points.count >= 2 else { return }

        let safeZoom = max(zoomScale, 1e-6)
        let baseWidth = CGFloat(5.5) / safeZoom
        let casingWidth = CGFloat(8.5) / safeZoom
        let hasSelection = (routeOverlay.anchorA != nil && routeOverlay.anchorB != nil)

        context.saveGState()
        context.setLineCap(.round)
        context.setLineJoin(.round)

        // Precompute CGPoints in overlay coordinate space
        let cgPoints: [CGPoint] = points.map { point(for: MKMapPoint($0.coordinate)) }

        // 1. Subtle outer casing for contrast against satellite/standard maps
        context.setStrokeColor(UIColor.black.withAlphaComponent(hasSelection ? 0.12 : 0.24).cgColor)
        context.setLineWidth(casingWidth)
        strokeSubpaths(points: points, cgPoints: cgPoints, in: context)

        // 2. Base full track
        let baseAlpha: CGFloat = hasSelection ? 0.30 : 0.96
        context.setLineWidth(baseWidth)

        if routeOverlay.colorMode == .speed && !hasSelection {
            for i in 0..<(points.count - 1) {
                guard points[i].segmentId == points[i + 1].segmentId else { continue }
                let color = RouteMath.speedColor(speed: points[i + 1].speed, for: routeOverlay.activityMode)
                context.setStrokeColor(color.withAlphaComponent(baseAlpha).cgColor)
                context.beginPath()
                context.move(to: cgPoints[i])
                context.addLine(to: cgPoints[i + 1])
                context.strokePath()
            }
        } else {
            let strokeColor = hasSelection
                ? UIColor.systemGray.withAlphaComponent(baseAlpha)
                : routeOverlay.customRouteColor.withAlphaComponent(baseAlpha)
            context.setStrokeColor(strokeColor.cgColor)
            strokeSubpaths(points: points, cgPoints: cgPoints, in: context)
        }

        // 3. Highlighted A -> B measured segment + dashed straight-line chord
        if let anchorA = routeOverlay.anchorA, let anchorB = routeOverlay.anchorB {
            let subCoords = RouteMath.segmentCoordinates(points: points, from: anchorA, to: anchorB)
            if subCoords.count >= 2 {
                let subCG = subCoords.map { point(for: MKMapPoint($0)) }

                // Dashed straight-line distance chord between A and B
                let ptA = point(for: MKMapPoint(anchorA.coordinate))
                let ptB = point(for: MKMapPoint(anchorB.coordinate))
                context.saveGState()
                context.setStrokeColor(UIColor(red: 0.92, green: 0.50, blue: 0.34, alpha: 0.65).cgColor)
                context.setLineWidth(CGFloat(2.4) / safeZoom)
                context.setLineDash(phase: 0, lengths: [CGFloat(7.0) / safeZoom, CGFloat(5.0) / safeZoom])
                context.beginPath()
                context.move(to: ptA)
                context.addLine(to: ptB)
                context.strokePath()
                context.restoreGState()

                // Luminous white casing beneath highlighted path
                context.setStrokeColor(UIColor.white.withAlphaComponent(0.95).cgColor)
                context.setLineWidth(CGFloat(11.5) / safeZoom)
                strokePath(cgPoints: subCG, in: context)

                // Highlighted A -> B segment in chosen route color
                context.setStrokeColor(routeOverlay.customRouteColor.cgColor)
                context.setLineWidth(CGFloat(7.2) / safeZoom)
                strokePath(cgPoints: subCG, in: context)
            }
        }

        context.restoreGState()
    }

    private func strokeSubpaths(points: [TrackPoint], cgPoints: [CGPoint], in context: CGContext) {
        context.beginPath()
        var started = false
        for i in 0..<points.count {
            if i == 0 || points[i].segmentId != points[i - 1].segmentId {
                context.move(to: cgPoints[i])
                started = true
            } else if started {
                context.addLine(to: cgPoints[i])
            }
        }
        context.strokePath()
    }

    private func strokePath(cgPoints: [CGPoint], in context: CGContext) {
        guard let first = cgPoints.first else { return }
        context.beginPath()
        context.move(to: first)
        for pt in cgPoints.dropFirst() {
            context.addLine(to: pt)
        }
        context.strokePath()
    }
}

// MARK: - Multi-Track Footprint Overview Overlay

struct FootprintTrackEntry {
    let id: UUID
    let title: String
    let mode: ActivityMode
    let points: [TrackPoint]
}

final class MultiTrackOverlay: NSObject, MKOverlay {
    let tracks: [FootprintTrackEntry]
    let selectedTrackID: UUID?
    let boundingMapRect: MKMapRect
    let coordinate: CLLocationCoordinate2D

    init(tracks: [FootprintTrackEntry], selectedTrackID: UUID? = nil) {
        self.tracks = tracks
        self.selectedTrackID = selectedTrackID
        let allCoords = tracks.flatMap { $0.points.map(\.coordinate) }
        if let rect = RouteMath.boundingMapRect(for: allCoords) {
            let insetX = -max(rect.size.width * 0.15, 1000)
            let insetY = -max(rect.size.height * 0.15, 1000)
            self.boundingMapRect = rect.insetBy(dx: insetX, dy: insetY)
            self.coordinate = MKMapPoint(x: rect.midX, y: rect.midY).coordinate
        } else {
            self.boundingMapRect = MKMapRect.world
            self.coordinate = CLLocationCoordinate2D(latitude: 31.23, longitude: 121.47)
        }
        super.init()
    }
}

final class MultiTrackOverlayRenderer: MKOverlayRenderer {
    private let multiOverlay: MultiTrackOverlay

    init(multiOverlay: MultiTrackOverlay) {
        self.multiOverlay = multiOverlay
        super.init(overlay: multiOverlay)
    }

    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        let safeZoom = max(zoomScale, 1e-6)
        let normalWidth = CGFloat(4.5) / safeZoom
        let selectedWidth = CGFloat(7.0) / safeZoom
        let hasSelection = multiOverlay.selectedTrackID != nil

        context.saveGState()
        context.setLineCap(.round)
        context.setLineJoin(.round)

        // Draw non-selected tracks first, then selected track on top
        let sortedTracks = multiOverlay.tracks.sorted { lhs, _ in
            lhs.id != multiOverlay.selectedTrackID
        }

        for entry in sortedTracks {
            guard entry.points.count >= 2 else { continue }
            let isSelected = (entry.id == multiOverlay.selectedTrackID)
            let cgPoints = entry.points.map { point(for: MKMapPoint($0.coordinate)) }

            // Casing
            context.setStrokeColor(UIColor.white.withAlphaComponent(isSelected ? 0.95 : 0.45).cgColor)
            context.setLineWidth((isSelected ? selectedWidth : normalWidth) + CGFloat(2.5) / safeZoom)
            strokeTrack(points: entry.points, cgPoints: cgPoints, in: context)

            // Main color
            let alpha: CGFloat = (!hasSelection || isSelected) ? 0.92 : 0.35
            context.setStrokeColor(entry.mode.uiColor.withAlphaComponent(alpha).cgColor)
            context.setLineWidth(isSelected ? selectedWidth : normalWidth)
            strokeTrack(points: entry.points, cgPoints: cgPoints, in: context)
        }

        context.restoreGState()
    }

    private func strokeTrack(points: [TrackPoint], cgPoints: [CGPoint], in context: CGContext) {
        context.beginPath()
        for i in 0..<points.count {
            if i == 0 || points[i].segmentId != points[i - 1].segmentId {
                context.move(to: cgPoints[i])
            } else {
                context.addLine(to: cgPoints[i])
            }
        }
        context.strokePath()
    }
}
