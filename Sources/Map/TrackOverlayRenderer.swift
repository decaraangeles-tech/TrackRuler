import CoreLocation
import MapKit
import UIKit

// MARK: - Single Track Custom Overlay (Converts stored WGS-84 -> China GCJ-02 for MapKit)

final class TrackRouteOverlay: NSObject, MKOverlay {
    let points: [TrackPoint]
    let displayCoordinates: [CLLocationCoordinate2D]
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
        let mappedCoords = points.map { ChinaCoordTransform.mapCoordinate(fromWGS84: $0.coordinate) }
        self.displayCoordinates = mappedCoords
        self.activityMode = activityMode
        self.colorMode = colorMode
        self.customRouteColor = customRouteColor
        self.anchorA = anchorA
        self.anchorB = anchorB

        if let rect = RouteMath.boundingMapRect(for: mappedCoords) {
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
        let coords = routeOverlay.displayCoordinates
        guard points.count >= 2 else { return }

        let safeZoom = max(zoomScale, 1e-6)
        let baseWidth = CGFloat(5.5) / safeZoom
        let casingWidth = CGFloat(8.5) / safeZoom
        let hasSelection = (routeOverlay.anchorA != nil && routeOverlay.anchorB != nil)

        context.saveGState()
        context.setLineCap(.round)
        context.setLineJoin(.round)

        let cgPoints: [CGPoint] = coords.map { point(for: MKMapPoint($0)) }

        context.setStrokeColor(UIColor.black.withAlphaComponent(hasSelection ? 0.12 : 0.22).cgColor)
        context.setLineWidth(casingWidth)
        strokeSubpaths(points: points, cgPoints: cgPoints, in: context)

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

        if let anchorA = routeOverlay.anchorA, let anchorB = routeOverlay.anchorB {
            let subWGS = RouteMath.segmentCoordinates(points: points, from: anchorA, to: anchorB)
            if subWGS.count >= 2 {
                let subCG = subWGS.map { point(for: MKMapPoint(ChinaCoordTransform.mapCoordinate(fromWGS84: $0))) }

                let ptA = point(for: MKMapPoint(ChinaCoordTransform.mapCoordinate(fromWGS84: anchorA.coordinate)))
                let ptB = point(for: MKMapPoint(ChinaCoordTransform.mapCoordinate(fromWGS84: anchorB.coordinate)))
                context.saveGState()
                context.setStrokeColor(UIColor(red: 0.92, green: 0.50, blue: 0.34, alpha: 0.65).cgColor)
                context.setLineWidth(CGFloat(2.4) / safeZoom)
                context.setLineDash(phase: 0, lengths: [CGFloat(7.0) / safeZoom, CGFloat(5.0) / safeZoom])
                context.beginPath()
                context.move(to: ptA)
                context.addLine(to: ptB)
                context.strokePath()
                context.restoreGState()

                context.setStrokeColor(UIColor.white.withAlphaComponent(0.95).cgColor)
                context.setLineWidth(CGFloat(11.5) / safeZoom)
                strokePath(cgPoints: subCG, in: context)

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

// MARK: - Planned Route Alternatives Overlay (Already in GCJ-02 from MKDirections!)

final class PlannedRoutesOverlay: NSObject, MKOverlay {
    let routes: [PlannedRouteOption]
    let selectedIndex: Int
    let accentColor: UIColor
    let boundingMapRect: MKMapRect
    let coordinate: CLLocationCoordinate2D

    init(routes: [PlannedRouteOption], selectedIndex: Int, accentColor: UIColor) {
        self.routes = routes
        self.selectedIndex = selectedIndex
        self.accentColor = accentColor

        let allCoords = routes.flatMap(\.coordinates)
        if let rect = RouteMath.boundingMapRect(for: allCoords) {
            let padX = -max(rect.size.width * 0.16, 800)
            let padY = -max(rect.size.height * 0.16, 800)
            self.boundingMapRect = rect.insetBy(dx: padX, dy: padY)
            self.coordinate = MKMapPoint(x: rect.midX, y: rect.midY).coordinate
        } else {
            self.boundingMapRect = MKMapRect.world
            self.coordinate = CLLocationCoordinate2D(latitude: 30.25, longitude: 120.15)
        }
        super.init()
    }
}

final class PlannedRoutesOverlayRenderer: MKOverlayRenderer {
    private let plannedOverlay: PlannedRoutesOverlay

    init(plannedOverlay: PlannedRoutesOverlay) {
        self.plannedOverlay = plannedOverlay
        super.init(overlay: plannedOverlay)
    }

    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        let routes = plannedOverlay.routes
        guard !routes.isEmpty else { return }

        let safeZoom = max(zoomScale, 1e-6)
        context.saveGState()
        context.setLineCap(.round)
        context.setLineJoin(.round)

        // Draw alternate routes underneath first
        for (idx, route) in routes.enumerated() where idx != plannedOverlay.selectedIndex {
            let coords = route.coordinates
            guard coords.count >= 2 else { continue }
            let cgPts = coords.map { point(for: MKMapPoint($0)) }

            context.setStrokeColor(UIColor.white.withAlphaComponent(0.70).cgColor)
            context.setLineWidth(CGFloat(8.5) / safeZoom)
            strokePolyline(cgPts, in: context)

            context.setStrokeColor(UIColor.systemGray2.withAlphaComponent(0.75).cgColor)
            context.setLineWidth(CGFloat(5.2) / safeZoom)
            strokePolyline(cgPts, in: context)
        }

        // Draw selected primary route on top with luminous jelly casing
        if routes.indices.contains(plannedOverlay.selectedIndex) {
            let coords = routes[plannedOverlay.selectedIndex].coordinates
            if coords.count >= 2 {
                let cgPts = coords.map { point(for: MKMapPoint($0)) }

                context.setStrokeColor(plannedOverlay.accentColor.withAlphaComponent(0.26).cgColor)
                context.setLineWidth(CGFloat(15.0) / safeZoom)
                strokePolyline(cgPts, in: context)

                context.setStrokeColor(UIColor.white.withAlphaComponent(0.95).cgColor)
                context.setLineWidth(CGFloat(10.5) / safeZoom)
                strokePolyline(cgPts, in: context)

                context.setStrokeColor(plannedOverlay.accentColor.cgColor)
                context.setLineWidth(CGFloat(6.8) / safeZoom)
                strokePolyline(cgPts, in: context)
            }
        }

        context.restoreGState()
    }

    private func strokePolyline(_ cgPts: [CGPoint], in context: CGContext) {
        guard let first = cgPts.first else { return }
        context.beginPath()
        context.move(to: first)
        for pt in cgPts.dropFirst() {
            context.addLine(to: pt)
        }
        context.strokePath()
    }
}

// MARK: - Multi-Track Footprint Overview Overlay (Converts WGS-84 -> GCJ-02)

struct FootprintTrackEntry {
    let id: UUID
    let title: String
    let mode: ActivityMode
    let points: [TrackPoint]
}

final class MultiTrackOverlay: NSObject, MKOverlay {
    let tracks: [FootprintTrackEntry]
    let displayCoordsPerTrack: [[CLLocationCoordinate2D]]
    let selectedTrackID: UUID?
    let boundingMapRect: MKMapRect
    let coordinate: CLLocationCoordinate2D

    init(tracks: [FootprintTrackEntry], selectedTrackID: UUID? = nil) {
        self.tracks = tracks
        let mapped = tracks.map { entry in
            entry.points.map { ChinaCoordTransform.mapCoordinate(fromWGS84: $0.coordinate) }
        }
        self.displayCoordsPerTrack = mapped
        self.selectedTrackID = selectedTrackID
        let allCoords = mapped.flatMap { $0 }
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

        let indexed = Array(multiOverlay.tracks.enumerated()).sorted { lhs, _ in
            lhs.element.id != multiOverlay.selectedTrackID
        }

        for (idx, entry) in indexed {
            guard entry.points.count >= 2 else { continue }
            let isSelected = (entry.id == multiOverlay.selectedTrackID)
            let cgPoints = multiOverlay.displayCoordsPerTrack[idx].map { point(for: MKMapPoint($0)) }

            context.setStrokeColor(UIColor.white.withAlphaComponent(isSelected ? 0.95 : 0.45).cgColor)
            context.setLineWidth((isSelected ? selectedWidth : normalWidth) + CGFloat(2.5) / safeZoom)
            strokeTrack(points: entry.points, cgPoints: cgPoints, in: context)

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
