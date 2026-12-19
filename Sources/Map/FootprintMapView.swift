import CoreLocation
import MapKit
import SwiftUI
import UIKit

struct FootprintMapView: UIViewRepresentable {
    let entries: [FootprintTrackEntry]
    let selectedTrackID: UUID?
    let mapStyle: MapStyleOption
    let showMapPOIs: Bool
    let appearanceMode: AppAppearanceMode
    let fitAllTrigger: Int
    var onSelectTrackID: ((UUID) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> MKMapView {
        let mapView = MKMapView(frame: .zero)
        mapView.delegate = context.coordinator
        mapView.showsCompass = true
        mapView.showsScale = true
        mapView.showsUserLocation = true
        mapView.overrideUserInterfaceStyle = appearanceMode.uiInterfaceStyle
        applyMapStyle(mapStyle, showPOIs: showMapPOIs, to: mapView)

        let tap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleTap(_:))
        )
        tap.cancelsTouchesInView = false
        mapView.addGestureRecognizer(tap)

        return mapView
    }

    func updateUIView(_ mapView: MKMapView, context: Context) {
        let coord = context.coordinator
        coord.parent = self

        if mapView.overrideUserInterfaceStyle != appearanceMode.uiInterfaceStyle {
            mapView.overrideUserInterfaceStyle = appearanceMode.uiInterfaceStyle
        }

        if coord.lastMapStyle != mapStyle || coord.lastShowMapPOIs != showMapPOIs {
            applyMapStyle(mapStyle, showPOIs: showMapPOIs, to: mapView)
            coord.lastMapStyle = mapStyle
            coord.lastShowMapPOIs = showMapPOIs
        }

        let fingerprint = FootprintFingerprint(
            ids: entries.map(\.id),
            selectedID: selectedTrackID
        )

        if coord.lastFingerprint != fingerprint {
            coord.lastFingerprint = fingerprint
            let existing = mapView.overlays.filter { $0 is MultiTrackOverlay }
            if !existing.isEmpty {
                mapView.removeOverlays(existing)
            }
            if !entries.isEmpty {
                let overlay = MultiTrackOverlay(tracks: entries, selectedTrackID: selectedTrackID)
                mapView.addOverlay(overlay, level: .aboveRoads)
                if !coord.hasFittedOnce {
                    fitAll(entries: entries, in: mapView, animated: false)
                    coord.hasFittedOnce = true
                }
            }
        }

        if coord.lastFitTrigger != fitAllTrigger {
            coord.lastFitTrigger = fitAllTrigger
            fitAll(entries: entries, in: mapView, animated: true)
        }
    }

    private func fitAll(entries: [FootprintTrackEntry], in mapView: MKMapView, animated: Bool) {
        let coords = entries.flatMap { $0.points.map { ChinaCoordTransform.mapCoordinate(fromWGS84: $0.coordinate) } }
        guard let rect = RouteMath.boundingMapRect(for: coords) else { return }
        let padding = UIEdgeInsets(top: 120, left: 40, bottom: 180, right: 40)
        mapView.setVisibleMapRect(rect, edgePadding: padding, animated: animated)
    }

    private func applyMapStyle(_ style: MapStyleOption, showPOIs: Bool, to mapView: MKMapView) {
        let poiFilter: MKPointOfInterestFilter = showPOIs ? .includingAll : .excludingAll
        switch style {
        case .standard:
            let cfg = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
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

    struct FootprintFingerprint: Equatable {
        let ids: [UUID]
        let selectedID: UUID?
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        var parent: FootprintMapView
        var lastMapStyle: MapStyleOption?
        var lastShowMapPOIs: Bool?
        var lastFingerprint: FootprintFingerprint?
        var lastFitTrigger: Int = -1
        var hasFittedOnce = false

        init(parent: FootprintMapView) {
            self.parent = parent
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard gesture.state == .ended,
                  let mapView = gesture.view as? MKMapView else {
                return
            }
            let tapPoint = gesture.location(in: mapView)

            var bestID: UUID?
            var bestDistance: CGFloat = 36.0

            for entry in parent.entries where entry.points.count >= 2 {
                if let anchor = RouteMath.closestAnchor(
                    toScreenPoint: tapPoint,
                    in: entry.points,
                    converter: { mapView.convert(ChinaCoordTransform.mapCoordinate(fromWGS84: $0), toPointTo: mapView) },
                    maxHitRadius: bestDistance
                ) {
                    let screenPt = mapView.convert(ChinaCoordTransform.mapCoordinate(fromWGS84: anchor.coordinate), toPointTo: mapView)
                    let dist = hypot(screenPt.x - tapPoint.x, screenPt.y - tapPoint.y)
                    if dist < bestDistance {
                        bestDistance = dist
                        bestID = entry.id
                    }
                }
            }

            if let hitID = bestID {
                let generator = UIImpactFeedbackGenerator(style: .light)
                generator.impactOccurred()
                parent.onSelectTrackID?(hitID)
            }
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let multi = overlay as? MultiTrackOverlay {
                return MultiTrackOverlayRenderer(multiOverlay: multi)
            }
            return MKOverlayRenderer(overlay: overlay)
        }
    }
}
