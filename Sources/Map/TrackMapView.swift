import CoreLocation
import MapKit
import SwiftUI
import UIKit

struct TrackMapView: UIViewRepresentable {
    let points: [TrackPoint]
    let waypoints: [TrackWaypoint]
    let places: [PlaceVisit]
    let activityMode: ActivityMode
    let mapStyle: MapStyleOption
    let colorMode: RouteColorMode
    let routeColorKey: String
    let customRouteUIColor: UIColor
    let showMapPOIs: Bool
    let milestoneInterval: MilestoneInterval
    let appearanceMode: AppAppearanceMode
    let showsUserLocation: Bool
    let followUserLocation: Bool
    let userLocation: CLLocation?

    // Two-point Segment Ruler
    let rulerModeEnabled: Bool
    let anchorA: RouteAnchor?
    let anchorB: RouteAnchor?
    let chartCursorAnchor: RouteAnchor?

    // Planned Route Search Overlay (already GCJ-02 from MKDirections / MKLocalSearch)
    var plannedOrigin: PlannedPlace? = nil
    var plannedDestination: PlannedPlace? = nil
    var plannedRoutes: [PlannedRouteOption] = []
    var selectedPlannedRouteIndex: Int = 0
    var fitPlannedRouteTrigger: Int = 0

    // Triggers
    let fitRouteTrigger: Int
    let recenterUserTrigger: Int

    // Callbacks
    var onTapRouteAnchor: ((RouteAnchor) -> Void)?
    var onDragRulerAnchor: ((Bool, RouteAnchor) -> Void)?
    var onSelectWaypoint: ((TrackWaypoint) -> Void)?
    var onSelectPlace: ((PlaceVisit) -> Void)?
    var onSelectPlannedRouteIndex: ((Int) -> Void)?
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
        mapView.overrideUserInterfaceStyle = appearanceMode.uiInterfaceStyle
        applyMapStyle(mapStyle, showPOIs: showMapPOIs, to: mapView)

        let tapRecognizer = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleMapTap(_:))
        )
        tapRecognizer.cancelsTouchesInView = false
        mapView.addGestureRecognizer(tapRecognizer)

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

        if mapView.overrideUserInterfaceStyle != appearanceMode.uiInterfaceStyle {
            mapView.overrideUserInterfaceStyle = appearanceMode.uiInterfaceStyle
        }

        if coord.lastMapStyle != mapStyle || coord.lastShowMapPOIs != showMapPOIs {
            applyMapStyle(mapStyle, showPOIs: showMapPOIs, to: mapView)
            coord.lastMapStyle = mapStyle
            coord.lastShowMapPOIs = showMapPOIs
        }

        // 1. Update Recorded Track Overlay
        let routeKey = RouteRenderKey(
            pointCount: points.count,
            lastPointID: points.last?.id,
            activityMode: activityMode,
            colorMode: colorMode,
            routeColorKey: routeColorKey,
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
                    customRouteColor: customRouteUIColor,
                    anchorA: anchorA,
                    anchorB: anchorB
                )
                mapView.addOverlay(overlay, level: .aboveRoads)
            }
        }

        // 2. Update Planned Routes Overlay
        let plannedKey = PlannedRenderKey(
            routeIDs: plannedRoutes.map(\.id),
            selectedIndex: selectedPlannedRouteIndex,
            routeColorKey: routeColorKey
        )
        if coord.lastPlannedKey != plannedKey {
            coord.lastPlannedKey = plannedKey
            let existing = mapView.overlays.filter { $0 is PlannedRoutesOverlay }
            if !existing.isEmpty {
                mapView.removeOverlays(existing)
            }
            if !plannedRoutes.isEmpty {
                let overlay = PlannedRoutesOverlay(
                    routes: plannedRoutes,
                    selectedIndex: selectedPlannedRouteIndex,
                    accentColor: customRouteUIColor
                )
                mapView.addOverlay(overlay, level: .aboveRoads)
            }
        }

        // 3. Update Annotations (All WGS-84 track items converted to GCJ-02 via ChinaCoordTransform!)
        let annotationKey = AnnotationRenderKey(
            pointCount: points.count,
            firstPointID: points.first?.id,
            lastPointID: points.last?.id,
            waypointIDs: waypoints.map(\.id),
            placeSignature: places.map { "\($0.id.uuidString):\($0.name)" },
            plannedOriginID: plannedOrigin?.id,
            plannedDestID: plannedDestination?.id,
            milestoneInterval: milestoneInterval,
            showsEndMarker: !followUserLocation
        )

        if coord.lastAnnotationKey != annotationKey {
            coord.lastAnnotationKey = annotationKey
            let stale = mapView.annotations.compactMap { $0 as? TrackAnnotation }.filter { ann in
                switch ann.kind {
                case .start, .end, .milestone, .waypoint, .placeVisit, .plannedOrigin, .plannedDestination:
                    return true
                case .rulerA, .rulerB, .chartCursor:
                    return false
                }
            }
            mapView.removeAnnotations(stale)

            var newAnnotations: [TrackAnnotation] = []
            if let first = points.first {
                newAnnotations.append(
                    TrackAnnotation(
                        kind: .start,
                        coordinate: ChinaCoordTransform.mapCoordinate(fromWGS84: first.coordinate),
                        title: "起点"
                    )
                )
            }
            if !followUserLocation, points.count >= 2, let last = points.last {
                newAnnotations.append(
                    TrackAnnotation(
                        kind: .end,
                        coordinate: ChinaCoordTransform.mapCoordinate(fromWGS84: last.coordinate),
                        title: "终点"
                    )
                )
            }
            if milestoneInterval != .off {
                let milestones = RouteMath.milestones(for: points, intervalMeters: milestoneInterval.rawValue)
                for m in milestones {
                    newAnnotations.append(
                        TrackAnnotation(
                            kind: .milestone(m.label),
                            coordinate: ChinaCoordTransform.mapCoordinate(fromWGS84: m.coordinate)
                        )
                    )
                }
            }
            for place in places {
                newAnnotations.append(
                    TrackAnnotation(
                        kind: .placeVisit(place),
                        coordinate: ChinaCoordTransform.mapCoordinate(fromWGS84: place.coordinate),
                        title: place.name,
                        subtitle: place.address
                    )
                )
            }
            for wp in waypoints {
                newAnnotations.append(
                    TrackAnnotation(
                        kind: .waypoint(wp),
                        coordinate: ChinaCoordTransform.mapCoordinate(fromWGS84: wp.coordinate),
                        title: wp.title,
                        subtitle: wp.note.isEmpty ? TrackFormatters.distance(wp.distanceOffset) : wp.note
                    )
                )
            }
            // Planned origin & destination are already GCJ-02 from MKLocalSearch
            if let orig = plannedOrigin {
                newAnnotations.append(
                    TrackAnnotation(kind: .plannedOrigin(orig.name), coordinate: orig.coordinate, title: orig.name)
                )
            }
            if let dest = plannedDestination {
                newAnnotations.append(
                    TrackAnnotation(kind: .plannedDestination(dest.name), coordinate: dest.coordinate, title: dest.name)
                )
            }
            mapView.addAnnotations(newAnnotations)
        }

        // 4. Sync Ruler A / B and Chart Cursor Pins (converted to GCJ-02)
        syncRulerPin(kind: .rulerA, targetAnchor: anchorA, in: mapView, existing: &coord.rulerAAnnotation)
        syncRulerPin(kind: .rulerB, targetAnchor: anchorB, in: mapView, existing: &coord.rulerBAnnotation)
        syncRulerPin(kind: .chartCursor, targetAnchor: chartCursorAnchor, in: mapView, existing: &coord.chartCursorAnnotation)

        // 5. Camera Controls
        if coord.lastFitPlannedTrigger != fitPlannedRouteTrigger {
            coord.lastFitPlannedTrigger = fitPlannedRouteTrigger
            let allPlannedCoords = plannedRoutes.flatMap(\.coordinates)
            if !allPlannedCoords.isEmpty, let rect = RouteMath.boundingMapRect(for: allPlannedCoords) {
                let padding = UIEdgeInsets(top: 135, left: 48, bottom: 290, right: 48)
                mapView.setVisibleMapRect(rect, edgePadding: padding, animated: true)
                coord.hasPerformedInitialCameraMove = true
            } else if let dest = plannedDestination {
                let region = MKCoordinateRegion(center: dest.coordinate, latitudinalMeters: 1200, longitudinalMeters: 1200)
                mapView.setRegion(region, animated: true)
                coord.hasPerformedInitialCameraMove = true
            }
        }

        if coord.lastFitTrigger != fitRouteTrigger, points.count >= 2 {
            coord.lastFitTrigger = fitRouteTrigger
            fitRoute(points: points, in: mapView, animated: coord.hasPerformedInitialCameraMove)
            coord.hasPerformedInitialCameraMove = true
        }

        if coord.lastRecenterTrigger != recenterUserTrigger {
            coord.lastRecenterTrigger = recenterUserTrigger
            let targetCoord: CLLocationCoordinate2D?
            if let mapUserLoc = mapView.userLocation.location {
                targetCoord = mapUserLoc.coordinate
            } else if let wgs = userLocation?.coordinate {
                targetCoord = ChinaCoordTransform.mapCoordinate(fromWGS84: wgs)
            } else {
                targetCoord = nil
            }
            if let c = targetCoord {
                let region = MKCoordinateRegion(center: c, latitudinalMeters: 700, longitudinalMeters: 700)
                mapView.setRegion(region, animated: true)
                coord.hasPerformedInitialCameraMove = true
            }
        } else if followUserLocation && plannedDestination == nil {
            let latestMapCoord: CLLocationCoordinate2D?
            if let lastPt = points.last {
                latestMapCoord = ChinaCoordTransform.mapCoordinate(fromWGS84: lastPt.coordinate)
            } else if let mapUser = mapView.userLocation.location {
                latestMapCoord = mapUser.coordinate
            } else if let wgs = userLocation?.coordinate {
                latestMapCoord = ChinaCoordTransform.mapCoordinate(fromWGS84: wgs)
            } else {
                latestMapCoord = nil
            }
            if let c = latestMapCoord {
                if !coord.hasPerformedInitialCameraMove {
                    let region = MKCoordinateRegion(center: c, latitudinalMeters: 700, longitudinalMeters: 700)
                    mapView.setRegion(region, animated: false)
                    coord.hasPerformedInitialCameraMove = true
                } else {
                    mapView.setCenter(c, animated: true)
                }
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
            let displayCoord = ChinaCoordTransform.mapCoordinate(fromWGS84: anchor.coordinate)
            if let current = existing {
                if abs(current.coordinate.latitude - displayCoord.latitude) > 1e-8 ||
                    abs(current.coordinate.longitude - displayCoord.longitude) > 1e-8 {
                    current.coordinate = displayCoord
                }
            } else {
                let title: String?
                switch kind {
                case .rulerA: title = "A 点"
                case .rulerB: title = "B 点"
                default: title = nil
                }
                let ann = TrackAnnotation(kind: kind, coordinate: displayCoord, title: title)
                existing = ann
                mapView.addAnnotation(ann)
            }
        } else if let current = existing {
            mapView.removeAnnotation(current)
            existing = nil
        }
    }

    private func fitRoute(points: [TrackPoint], in mapView: MKMapView, animated: Bool) {
        let coords = points.map { ChinaCoordTransform.mapCoordinate(fromWGS84: $0.coordinate) }
        guard let rect = RouteMath.boundingMapRect(for: coords) else { return }
        let padding = UIEdgeInsets(top: 120, left: 44, bottom: 265, right: 44)
        mapView.setVisibleMapRect(rect, edgePadding: padding, animated: animated)
    }

    private func applyMapStyle(_ style: MapStyleOption, showPOIs: Bool, to mapView: MKMapView) {
        let poiFilter: MKPointOfInterestFilter = showPOIs ? .includingAll : .excludingAll
        switch style {
        case .standard:
            let cfg = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
            cfg.showsTraffic = false
            cfg.pointOfInterestFilter = poiFilter
            mapView.preferredConfiguration = cfg
        case .satellite:
            mapView.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .flat)
        case .hybrid:
            let cfg = MKHybridMapConfiguration(elevationStyle: .flat)
            cfg.pointOfInterestFilter = poiFilter
            mapView.preferredConfiguration = cfg
        }
    }

    struct RouteRenderKey: Equatable {
        let pointCount: Int
        let lastPointID: UUID?
        let activityMode: ActivityMode
        let colorMode: RouteColorMode
        let routeColorKey: String
        let anchorA: RouteAnchor?
        let anchorB: RouteAnchor?
    }

    struct PlannedRenderKey: Equatable {
        let routeIDs: [UUID]
        let selectedIndex: Int
        let routeColorKey: String
    }

    struct AnnotationRenderKey: Equatable {
        let pointCount: Int
        let firstPointID: UUID?
        let lastPointID: UUID?
        let waypointIDs: [UUID]
        let placeSignature: [String]
        let plannedOriginID: UUID?
        let plannedDestID: UUID?
        let milestoneInterval: MilestoneInterval
        let showsEndMarker: Bool
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: TrackMapView
        var lastMapStyle: MapStyleOption?
        var lastShowMapPOIs: Bool?
        var lastRouteKey: RouteRenderKey?
        var lastPlannedKey: PlannedRenderKey?
        var lastAnnotationKey: AnnotationRenderKey?
        var lastFitTrigger: Int = -1
        var lastFitPlannedTrigger: Int = -1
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
                  let mapView = gesture.view as? MKMapView else {
                return
            }

            let tapPoint = gesture.location(in: mapView)
            if let hit = mapView.hitTest(tapPoint, with: nil), hit is MKAnnotationView {
                return
            }

            // 1. If alternate planned routes are shown, let user tap any route line on map to switch!
            if parent.plannedRoutes.count > 1, !parent.rulerModeEnabled {
                var bestIdx: Int?
                var bestDist: CGFloat = 32.0
                for (idx, route) in parent.plannedRoutes.enumerated() {
                    let coords = route.coordinates
                    guard coords.count >= 2 else { continue }
                    let d = minScreenDistance(from: tapPoint, to: coords, in: mapView)
                    if d < bestDist {
                        bestDist = d
                        bestIdx = idx
                    }
                }
                if let chosen = bestIdx, chosen != parent.selectedPlannedRouteIndex {
                    let generator = UIImpactFeedbackGenerator(style: .light)
                    generator.impactOccurred()
                    parent.onSelectPlannedRouteIndex?(chosen)
                    return
                }
            }

            // 2. Two-point Segment Ruler tap-to-snap (converts WGS-84 points to GCJ-02 screen space!)
            guard parent.rulerModeEnabled, parent.points.count >= 2 else { return }
            if let snapped = RouteMath.closestAnchor(
                toScreenPoint: tapPoint,
                in: parent.points,
                converter: { wgsCoord in
                    let mapCoord = ChinaCoordTransform.mapCoordinate(fromWGS84: wgsCoord)
                    return mapView.convert(mapCoord, toPointTo: mapView)
                },
                maxHitRadius: 50.0
            ) {
                let generator = UIImpactFeedbackGenerator(style: .medium)
                generator.impactOccurred()
                parent.onTapRouteAnchor?(snapped)
            }
        }

        private func minScreenDistance(
            from tap: CGPoint,
            to coords: [CLLocationCoordinate2D],
            in mapView: MKMapView
        ) -> CGFloat {
            var bestSq = CGFloat.greatestFiniteMagnitude
            var prev = mapView.convert(coords[0], toPointTo: mapView)
            for i in 1..<coords.count {
                let curr = mapView.convert(coords[i], toPointTo: mapView)
                let dx = curr.x - prev.x
                let dy = curr.y - prev.y
                let lenSq = dx * dx + dy * dy
                let t: CGFloat = lenSq > 1e-6
                    ? min(1, max(0, ((tap.x - prev.x) * dx + (tap.y - prev.y) * dy) / lenSq))
                    : 0
                let px = prev.x + t * dx
                let py = prev.y + t * dy
                let dSq = (tap.x - px) * (tap.x - px) + (tap.y - py) * (tap.y - py)
                if dSq < bestSq { bestSq = dSq }
                prev = curr
            }
            return sqrt(bestSq)
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let routeOverlay = overlay as? TrackRouteOverlay {
                return TrackRouteOverlayRenderer(routeOverlay: routeOverlay)
            }
            if let plannedOverlay = overlay as? PlannedRoutesOverlay {
                return PlannedRoutesOverlayRenderer(plannedOverlay: plannedOverlay)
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
            case .placeVisit: reuseID = "ann.place"
            case .plannedOrigin: reuseID = "ann.planOrigin"
            case .plannedDestination: reuseID = "ann.planDest"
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
                    fill: UIColor(red: 0.25, green: 0.67, blue: 0.54, alpha: 1),
                    size: 26,
                    fontSize: 11
                )
                view.displayPriority = .required
                view.zPriority = MKAnnotationViewZPriority(rawValue: 600)

            case .end:
                view.image = TrackAnnotationBadgeFactory.circleBadge(
                    text: "终",
                    fill: UIColor(red: 0.92, green: 0.50, blue: 0.34, alpha: 1),
                    size: 26,
                    fontSize: 11
                )
                view.displayPriority = .required
                view.zPriority = MKAnnotationViewZPriority(rawValue: 600)

            case .milestone(let label):
                view.image = TrackAnnotationBadgeFactory.milestonePill(text: label)
                view.displayPriority = .defaultLow
                view.zPriority = MKAnnotationViewZPriority(rawValue: 400)

            case .placeVisit(let place):
                view.image = TrackAnnotationBadgeFactory.placeVisitPill(name: place.name)
                view.displayPriority = .defaultHigh
                view.zPriority = MKAnnotationViewZPriority(rawValue: 750)

            case .plannedOrigin(let name):
                view.image = TrackAnnotationBadgeFactory.destinationBadge(name: "起·\(name)", isOrigin: true)
                view.displayPriority = .required
                view.zPriority = MKAnnotationViewZPriority(rawValue: 850)

            case .plannedDestination(let name):
                view.image = TrackAnnotationBadgeFactory.destinationBadge(name: "终·\(name)", isOrigin: false)
                view.displayPriority = .required
                view.zPriority = MKAnnotationViewZPriority(rawValue: 860)

            case .waypoint(let wp):
                view.image = TrackAnnotationBadgeFactory.waypointPin(hasPhoto: wp.photoFileName != nil)
                view.displayPriority = .defaultHigh
                view.zPriority = MKAnnotationViewZPriority(rawValue: 720)

            case .rulerA:
                view.image = TrackAnnotationBadgeFactory.circleBadge(
                    text: "A",
                    fill: UIColor(red: 0.25, green: 0.67, blue: 0.54, alpha: 1),
                    size: 36,
                    fontSize: 16
                )
                view.isDraggable = true
                view.displayPriority = .required
                view.zPriority = .max

            case .rulerB:
                view.image = TrackAnnotationBadgeFactory.circleBadge(
                    text: "B",
                    fill: UIColor(red: 0.92, green: 0.50, blue: 0.34, alpha: 1),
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
            switch trackAnn.kind {
            case .waypoint(let wp):
                parent.onSelectWaypoint?(wp)
                mapView.deselectAnnotation(trackAnn, animated: false)
            case .placeVisit(let place):
                parent.onSelectPlace?(place)
                mapView.deselectAnnotation(trackAnn, animated: false)
            default:
                break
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
                // Convert dragged GCJ-02 map pin coordinate back to WGS-84 before snapping to route
                let wgsCoord = ChinaCoordTransform.gcj02ToWgs84(trackAnn.coordinate)
                if let snapped = RouteMath.closestAnchor(
                    toCoordinate: wgsCoord,
                    in: parent.points
                ) {
                    trackAnn.coordinate = ChinaCoordTransform.mapCoordinate(fromWGS84: snapped.coordinate)
                    let generator = UIImpactFeedbackGenerator(style: .light)
                    generator.impactOccurred()
                    parent.onDragRulerAnchor?(isA, snapped)
                }
            }
        }

        func mapView(_ mapView: MKMapView, regionWillChangeAnimated animated: Bool) {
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
