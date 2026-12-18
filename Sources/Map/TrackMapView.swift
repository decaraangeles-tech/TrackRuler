import CoreLocation
import MapKit
import SwiftUI
import UIKit

struct TrackMapView: UIViewRepresentable {
    let points: [TrackPoint]
    let waypoints: [TrackWaypoint]
    let activityMode: ActivityMode
    let mapStyle: MapStyleOption
    let colorMode: RouteColorMode
    let milestoneInterval: MilestoneInterval
    let showsUserLocation: Bool
    let followUserLocation: Bool
    let userLocation: CLLocation?

    // Two-point Segment Ruler
    let rulerModeEnabled: Bool
    let anchorA: RouteAnchor?
    let anchorB: RouteAnchor?
    let chartCursorAnchor: RouteAnchor?

    // Triggers
    let fitRouteTrigger: Int
    let recenterUserTrigger: Int

    // Callbacks
    var onTapRouteAnchor: ((RouteAnchor) -> Void)?
    var onDragRulerAnchor: ((Bool, RouteAnchor) -> Void)? // (isAnchorA, snappedAnchor)
    var onSelectWaypoint: ((TrackWaypoint) -> Void)?
    var onUserPannedMap: (() -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> MKMapView {
        let mapView = MKMapView(frame: .zero)
        mapView.delegate = context.coordinator
        mapView.showsCompass = true
        mapView.showsScale = true
        mapView.showsUserLocation = showsUserLocation
        mapView.isRotateEnabled = true
        mapView.isPitchEnabled = false
        applyMapStyle(mapStyle, to: mapView)

        let tapRecognizer = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleMapTap(_:))
        )
        tapRecognizer.cancelsTouchesInView = false
        mapView.addGestureRecognizer(tapRecognizer)

        // Default region (Hangzhou / East China) until GPS or route bounds arrive
        let defaultRegion = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 30.25, longitude: 120.15),
            latitudinalMeters: 3000,
            longitudinalMeters: 3000
        )
        mapView.setRegion(defaultRegion, animated: false)

        return mapView
    }

    func updateUIView(_ mapView: MKMapView, context: Context) {
        let coord = context.coordinator
        coord.parent = self

        if mapView.showsUserLocation != showsUserLocation {
            mapView.showsUserLocation = showsUserLocation
        }

        if coord.lastMapStyle != mapStyle {
            applyMapStyle(mapStyle, to: mapView)
            coord.lastMapStyle = mapStyle
        }

        // Redraw route overlay only when relevant inputs actually change (prevents 1s clock flicker)
        let routeKey = RouteRenderKey(
            pointCount: points.count,
            lastPointID: points.last?.id,
            activityMode: activityMode,
            colorMode: colorMode,
            anchorA: anchorA,
            anchorB: anchorB
        )

        if coord.lastRouteKey != routeKey {
            coord.lastRouteKey = routeKey
            let existing = mapView.overlays.filter { $0 is TrackRouteOverlay }
            if !existing.isEmpty {
                mapView.removeOverlays(existing)
            }
            if points.count >= 2 {
                let overlay = TrackRouteOverlay(
                    points: points,
                    activityMode: activityMode,
                    colorMode: colorMode,
                    anchorA: anchorA,
                    anchorB: anchorB
                )
                mapView.addOverlay(overlay, level: .aboveRoads)
            }
        }

        // Update static annotations (start, end, milestones, waypoints) only when changed
        let annotationKey = AnnotationRenderKey(
            pointCount: points.count,
            firstPointID: points.first?.id,
            lastPointID: points.last?.id,
            waypointIDs: waypoints.map(\.id),
            milestoneInterval: milestoneInterval,
            showsEndMarker: !followUserLocation
        )

        if coord.lastAnnotationKey != annotationKey {
            coord.lastAnnotationKey = annotationKey
            let stale = mapView.annotations.compactMap { $0 as? TrackAnnotation }.filter { ann in
                switch ann.kind {
                case .start, .end, .milestone, .waypoint: return true
                case .rulerA, .rulerB, .chartCursor: return false
                }
            }
            mapView.removeAnnotations(stale)

            var newAnnotations: [TrackAnnotation] = []
            if let first = points.first {
                newAnnotations.append(TrackAnnotation(kind: .start, coordinate: first.coordinate, title: "起点"))
            }
            if !followUserLocation, points.count >= 2, let last = points.last {
                newAnnotations.append(TrackAnnotation(kind: .end, coordinate: last.coordinate, title: "终点"))
            }
            if milestoneInterval != .off {
                let milestones = RouteMath.milestones(for: points, intervalMeters: milestoneInterval.rawValue)
                for m in milestones {
                    newAnnotations.append(TrackAnnotation(kind: .milestone(m.label), coordinate: m.coordinate))
                }
            }
            for wp in waypoints {
                newAnnotations.append(
                    TrackAnnotation(
                        kind: .waypoint(wp),
                        coordinate: wp.coordinate,
                        title: wp.title,
                        subtitle: wp.note.isEmpty ? TrackFormatters.distance(wp.distanceOffset) : wp.note
                    )
                )
            }
            mapView.addAnnotations(newAnnotations)
        }

        // Update dynamic Ruler A / B and Chart Cursor pins smoothly
        syncRulerPin(kind: .rulerA, targetAnchor: anchorA, in: mapView, existing: &coord.rulerAAnnotation)
        syncRulerPin(kind: .rulerB, targetAnchor: anchorB, in: mapView, existing: &coord.rulerBAnnotation)
        syncRulerPin(kind: .chartCursor, targetAnchor: chartCursorAnchor, in: mapView, existing: &coord.chartCursorAnnotation)

        // Camera: Fit route trigger
        if coord.lastFitTrigger != fitRouteTrigger, points.count >= 2 {
            coord.lastFitTrigger = fitRouteTrigger
            fitRoute(points: points, in: mapView, animated: coord.hasPerformedInitialCameraMove)
            coord.hasPerformedInitialCameraMove = true
        }

        // Camera: Re-center on user trigger or live follow
        if coord.lastRecenterTrigger != recenterUserTrigger {
            coord.lastRecenterTrigger = recenterUserTrigger
            if let loc = userLocation ?? mapView.userLocation.location {
                let region = MKCoordinateRegion(
                    center: loc.coordinate,
                    latitudinalMeters: 650,
                    longitudinalMeters: 650
                )
                mapView.setRegion(region, animated: true)
                coord.hasPerformedInitialCameraMove = true
            }
        } else if followUserLocation, let latestCoord = points.last?.coordinate ?? userLocation?.coordinate {
            if !coord.hasPerformedInitialCameraMove {
                let region = MKCoordinateRegion(center: latestCoord, latitudinalMeters: 650, longitudinalMeters: 650)
                mapView.setRegion(region, animated: false)
                coord.hasPerformedInitialCameraMove = true
            } else {
                mapView.setCenter(latestCoord, animated: true)
            }
        }
    }

    private func syncRulerPin(
        kind: TrackAnnotation.Kind,
        targetAnchor: RouteAnchor?,
        in mapView: MKMapView,
        existing: inout TrackAnnotation?
    ) {
        if let anchor = targetAnchor {
            if let current = existing {
                if abs(current.coordinate.latitude - anchor.latitude) > 1e-8 ||
                    abs(current.coordinate.longitude - anchor.longitude) > 1e-8 {
                    current.coordinate = anchor.coordinate
                }
            } else {
                let title: String?
                switch kind {
                case .rulerA: title = "A 点"
                case .rulerB: title = "B 点"
                default: title = nil
                }
                let ann = TrackAnnotation(kind: kind, coordinate: anchor.coordinate, title: title)
                existing = ann
                mapView.addAnnotation(ann)
            }
        } else if let current = existing {
            mapView.removeAnnotation(current)
            existing = nil
        }
    }

    private func fitRoute(points: [TrackPoint], in mapView: MKMapView, animated: Bool) {
        let coords = points.map(\.coordinate)
        guard let rect = RouteMath.boundingMapRect(for: coords) else { return }
        let padding = UIEdgeInsets(top: 120, left: 44, bottom: 260, right: 44)
        mapView.setVisibleMapRect(rect, edgePadding: padding, animated: animated)
    }

    private func applyMapStyle(_ style: MapStyleOption, to mapView: MKMapView) {
        switch style {
        case .standard:
            let cfg = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .default)
            cfg.showsTraffic = false
            mapView.preferredConfiguration = cfg
        case .satellite:
            mapView.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .flat)
        case .hybrid:
            mapView.preferredConfiguration = MKHybridMapConfiguration(elevationStyle: .flat)
        }
    }

    // MARK: - Keys for Efficient Diffing

    private struct RouteRenderKey: Equatable {
        let pointCount: Int
        let lastPointID: UUID?
        let activityMode: ActivityMode
        let colorMode: RouteColorMode
        let anchorA: RouteAnchor?
        let anchorB: RouteAnchor?
    }

    private struct AnnotationRenderKey: Equatable {
        let pointCount: Int
        let firstPointID: UUID?
        let lastPointID: UUID?
        let waypointIDs: [UUID]
        let milestoneInterval: MilestoneInterval
        let showsEndMarker: Bool
    }

    // MARK: - Coordinator

    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: TrackMapView
        var lastMapStyle: MapStyleOption?
        var lastRouteKey: RouteRenderKey?
        var lastAnnotationKey: AnnotationRenderKey?
        var lastFitTrigger: Int = -1
        var lastRecenterTrigger: Int = -1
        var hasPerformedInitialCameraMove = false

        var rulerAAnnotation: TrackAnnotation?
        var rulerBAnnotation: TrackAnnotation?
        var chartCursorAnnotation: TrackAnnotation?

        init(parent: TrackMapView) {
            self.parent = parent
        }

        @objc func handleMapTap(_ gesture: UITapGestureRecognizer) {
            guard gesture.state == .ended,
                  parent.rulerModeEnabled,
                  parent.points.count >= 2,
                  let mapView = gesture.view as? MKMapView else {
                return
            }

            let tapPoint = gesture.location(in: mapView)
            // Avoid intercepting taps intended for waypoint or ruler annotation pins
            if let hit = mapView.hitTest(tapPoint, with: nil), hit is MKAnnotationView {
                return
            }
            if let snapped = RouteMath.closestAnchor(
                toScreenPoint: tapPoint,
                in: parent.points,
                converter: { mapView.convert($0, toPointTo: mapView) },
                maxHitRadius: 50.0
            ) {
                let generator = UIImpactFeedbackGenerator(style: .medium)
                generator.impactOccurred()
                parent.onTapRouteAnchor?(snapped)
            }
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let routeOverlay = overlay as? TrackRouteOverlay {
                return TrackRouteOverlayRenderer(routeOverlay: routeOverlay)
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let trackAnn = annotation as? TrackAnnotation else { return nil }

            let reuseID: String
            switch trackAnn.kind {
            case .start: reuseID = "ann.start"
            case .end: reuseID = "ann.end"
            case .milestone: reuseID = "ann.milestone"
            case .waypoint: reuseID = "ann.waypoint"
            case .rulerA: reuseID = "ann.rulerA"
            case .rulerB: reuseID = "ann.rulerB"
            case .chartCursor: reuseID = "ann.cursor"
            }

            let view = mapView.dequeueReusableAnnotationView(withIdentifier: reuseID)
                ?? MKAnnotationView(annotation: trackAnn, reuseIdentifier: reuseID)
            view.annotation = trackAnn
            view.canShowCallout = false
            view.isDraggable = false
            view.collisionMode = .none

            switch trackAnn.kind {
            case .start:
                view.image = TrackAnnotationBadgeFactory.circleBadge(
                    text: "起",
                    fill: UIColor(red: 0.06, green: 0.72, blue: 0.51, alpha: 1),
                    size: 28,
                    fontSize: 12
                )
                view.displayPriority = .required
                view.zPriority = MKAnnotationViewZPriority(rawValue: 600)

            case .end:
                view.image = TrackAnnotationBadgeFactory.circleBadge(
                    text: "终",
                    fill: UIColor(red: 0.94, green: 0.27, blue: 0.27, alpha: 1),
                    size: 28,
                    fontSize: 12
                )
                view.displayPriority = .required
                view.zPriority = MKAnnotationViewZPriority(rawValue: 600)

            case .milestone(let label):
                view.image = TrackAnnotationBadgeFactory.milestonePill(text: label)
                view.displayPriority = .defaultLow
                view.zPriority = MKAnnotationViewZPriority(rawValue: 400)

            case .waypoint(let wp):
                view.image = TrackAnnotationBadgeFactory.waypointPin(hasPhoto: wp.photoFileName != nil)
                view.displayPriority = .defaultHigh
                view.zPriority = MKAnnotationViewZPriority(rawValue: 700)

            case .rulerA:
                view.image = TrackAnnotationBadgeFactory.circleBadge(
                    text: "A",
                    fill: UIColor(red: 0.04, green: 0.52, blue: 0.98, alpha: 1),
                    size: 36,
                    fontSize: 16
                )
                view.isDraggable = true
                view.displayPriority = .required
                view.zPriority = .max

            case .rulerB:
                view.image = TrackAnnotationBadgeFactory.circleBadge(
                    text: "B",
                    fill: UIColor(red: 0.98, green: 0.45, blue: 0.09, alpha: 1),
                    size: 36,
                    fontSize: 16
                )
                view.isDraggable = true
                view.displayPriority = .required
                view.zPriority = .max

            case .chartCursor:
                view.image = TrackAnnotationBadgeFactory.chartCursorDot()
                view.displayPriority = .required
                view.zPriority = MKAnnotationViewZPriority(rawValue: 900)
            }

            return view
        }

        func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
            guard let trackAnn = view.annotation as? TrackAnnotation else { return }
            if case .waypoint(let wp) = trackAnn.kind {
                parent.onSelectWaypoint?(wp)
                mapView.deselectAnnotation(trackAnn, animated: false)
            }
        }

        func mapView(
            _ mapView: MKMapView,
            annotationView view: MKAnnotationView,
            didChange newState: MKAnnotationView.DragState,
            fromOldState oldState: MKAnnotationView.DragState
        ) {
            guard let trackAnn = view.annotation as? TrackAnnotation else { return }
            let isA: Bool
            switch trackAnn.kind {
            case .rulerA: isA = true
            case .rulerB: isA = false
            default: return
            }

            if newState == .ending || newState == .canceling {
                view.setDragState(.none, animated: true)
                if let snapped = RouteMath.closestAnchor(
                    toCoordinate: trackAnn.coordinate,
                    in: parent.points
                ) {
                    trackAnn.coordinate = snapped.coordinate
                    let generator = UIImpactFeedbackGenerator(style: .light)
                    generator.impactOccurred()
                    parent.onDragRulerAnchor?(isA, snapped)
                }
            }
        }

        func mapView(_ mapView: MKMapView, regionWillChangeAnimated animated: Bool) {
            // Detect user manual pan/zoom gesture to stop forced auto-follow
            if let gestureRecognizers = mapView.subviews.first?.gestureRecognizers {
                let isUserGesture = gestureRecognizers.contains {
                    $0.state == .began || $0.state == .changed
                }
                if isUserGesture {
                    parent.onUserPannedMap?()
                }
            }
        }
    }
}
