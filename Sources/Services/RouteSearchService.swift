import CoreLocation
import Foundation
import MapKit
import Observation

enum RouteTransportMode: String, CaseIterable, Identifiable {
    case driving
    case walking
    case transit

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .driving: return "驾车"
        case .walking: return "步行"
        case .transit: return "公交"
        }
    }

    var systemImage: String {
        switch self {
        case .driving: return "car.fill"
        case .walking: return "figure.walk"
        case .transit: return "bus.fill"
        }
    }

    var mkTransportType: MKDirectionsTransportType {
        switch self {
        case .driving: return .automobile
        case .walking: return .walking
        case .transit: return .transit
        }
    }
}

struct PlannedPlace: Equatable, Identifiable {
    let id: UUID
    let name: String
    let subtitle: String
    let latitude: Double   // Already in MapKit display coordinate space (GCJ-02 in China)
    let longitude: Double

    init(
        id: UUID = UUID(),
        name: String,
        subtitle: String = "",
        coordinate: CLLocationCoordinate2D
    ) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.latitude = coordinate.latitude
        self.longitude = coordinate.longitude
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

struct PlannedRouteOption: Identifiable, Equatable {
    let id: UUID
    let index: Int
    let name: String
    let distanceMeters: Double
    let expectedTravelTime: TimeInterval
    let latitudes: [Double]
    let longitudes: [Double]

    var coordinates: [CLLocationCoordinate2D] {
        zip(latitudes, longitudes).map { CLLocationCoordinate2D(latitude: $0, longitude: $1) }
    }
}

struct SearchSuggestionItem: Identifiable, Hashable {
    let id = UUID()
    let title: String
    let subtitle: String
}

@Observable
final class RouteSearchService {
    var queryText: String = "" {
        didSet {
            let trimmed = queryText.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                suggestions = []
            } else {
                completer.queryFragment = trimmed
            }
        }
    }

    var suggestions: [SearchSuggestionItem] = []
    var searchResults: [PlannedPlace] = []
    var isSearchingPlaces: Bool = false

    // Active Route Planning State
    var originPlace: PlannedPlace? = nil          // nil means "当前位置"
    var destinationPlace: PlannedPlace? = nil
    var transportMode: RouteTransportMode = .driving
    var routeOptions: [PlannedRouteOption] = []
    var selectedRouteIndex: Int = 0
    var isCalculatingRoutes: Bool = false
    var routeErrorMessage: String?

    var hasActivePlan: Bool {
        destinationPlace != nil
    }

    var selectedRoute: PlannedRouteOption? {
        guard routeOptions.indices.contains(selectedRouteIndex) else { return nil }
        return routeOptions[selectedRouteIndex]
    }

    private let completer = MKLocalSearchCompleter()
    private let completerProxy = CompleterDelegateProxy()
    private var rawCompletions: [MKLocalSearchCompletion] = []
    private var searchTask: Task<Void, Never>?
    private var routeTask: Task<Void, Never>?

    init() {
        completer.resultTypes = [.address, .pointOfInterest]
        completerProxy.onResults = { [weak self] results in
            DispatchQueue.main.async {
                self?.rawCompletions = results
                self?.suggestions = results.prefix(12).map {
                    SearchSuggestionItem(title: $0.title, subtitle: $0.subtitle)
                }
            }
        }
        completer.delegate = completerProxy
    }

    func updateSearchBiasRegion(around wgs84Coord: CLLocationCoordinate2D?) {
        guard let wgs = wgs84Coord else { return }
        let mapCoord = ChinaCoordTransform.mapCoordinate(fromWGS84: wgs)
        completer.region = MKCoordinateRegion(
            center: mapCoord,
            latitudinalMeters: 30_000,
            longitudinalMeters: 30_000
        )
    }

    func performKeywordSearch(biasWGS84: CLLocationCoordinate2D?) {
        let query = queryText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        searchTask?.cancel()
        isSearchingPlaces = true

        searchTask = Task {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = query
            if let wgs = biasWGS84 {
                let mapCoord = ChinaCoordTransform.mapCoordinate(fromWGS84: wgs)
                request.region = MKCoordinateRegion(
                    center: mapCoord,
                    latitudinalMeters: 50_000,
                    longitudinalMeters: 50_000
                )
            }
            do {
                let response = try await MKLocalSearch(request: request).start()
                let places = response.mapItems.compactMap { Self.makePlace(from: $0) }
                await MainActor.run {
                    self.searchResults = places
                    self.isSearchingPlaces = false
                }
            } catch {
                await MainActor.run {
                    self.searchResults = []
                    self.isSearchingPlaces = false
                }
            }
        }
    }

    func resolveSuggestion(
        at index: Int,
        biasWGS84: CLLocationCoordinate2D?,
        completion: @escaping (PlannedPlace?) -> Void
    ) {
        guard rawCompletions.indices.contains(index) else {
            completion(nil)
            return
        }
        let targetCompletion = rawCompletions[index]
        isSearchingPlaces = true

        Task {
            let request = MKLocalSearch.Request(completion: targetCompletion)
            if let wgs = biasWGS84 {
                let mapCoord = ChinaCoordTransform.mapCoordinate(fromWGS84: wgs)
                request.region = MKCoordinateRegion(
                    center: mapCoord,
                    latitudinalMeters: 50_000,
                    longitudinalMeters: 50_000
                )
            }
            do {
                let response = try await MKLocalSearch(request: request).start()
                let place = response.mapItems.first.flatMap { Self.makePlace(from: $0) }
                await MainActor.run {
                    self.isSearchingPlaces = false
                    completion(place)
                }
            } catch {
                await MainActor.run {
                    self.isSearchingPlaces = false
                    completion(nil)
                }
            }
        }
    }

    func calculateRoutes(userWGS84: CLLocationCoordinate2D?) {
        guard let dest = destinationPlace else { return }
        routeTask?.cancel()
        isCalculatingRoutes = true
        routeErrorMessage = nil

        let chosenMode = transportMode
        let customOrigin = originPlace

        routeTask = Task {
            let request = MKDirections.Request()
            if let origin = customOrigin {
                request.source = MKMapItem(placemark: MKPlacemark(coordinate: origin.coordinate))
            } else if let userWGS = userWGS84 {
                let userMapCoord = ChinaCoordTransform.mapCoordinate(fromWGS84: userWGS)
                request.source = MKMapItem(placemark: MKPlacemark(coordinate: userMapCoord))
            } else {
                request.source = MKMapItem.forCurrentLocation()
            }

            request.destination = MKMapItem(placemark: MKPlacemark(coordinate: dest.coordinate))
            request.transportType = chosenMode.mkTransportType
            request.requestsAlternateRoutes = true

            do {
                let response = try await MKDirections(request: request).calculate()
                let built: [PlannedRouteOption] = response.routes.enumerated().map { idx, route in
                    let count = route.polyline.pointCount
                    var coords = Array(repeating: kCLLocationCoordinate2DInvalid, count: count)
                    route.polyline.getCoordinates(&coords, range: NSRange(location: 0, length: count))
                    let cleanName = route.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    return PlannedRouteOption(
                        id: UUID(),
                        index: idx,
                        name: cleanName.isEmpty ? "路线方案 \(idx + 1)" : cleanName,
                        distanceMeters: route.distance,
                        expectedTravelTime: route.expectedTravelTime,
                        latitudes: coords.map(\.latitude),
                        longitudes: coords.map(\.longitude)
                    )
                }

                await MainActor.run {
                    self.routeOptions = built
                    self.selectedRouteIndex = 0
                    self.isCalculatingRoutes = false
                    if built.isEmpty {
                        self.routeErrorMessage = "未找到可用的\(chosenMode.displayName)路线，可尝试切换其他出行方式。"
                    }
                }
            } catch {
                await MainActor.run {
                    self.routeOptions = []
                    self.selectedRouteIndex = 0
                    self.isCalculatingRoutes = false
                    self.routeErrorMessage = (chosenMode == .transit)
                        ? "当前区域暂不支持公交实时规划，请切换「驾车」或「步行」查看路线与距离。"
                        : "路线计算失败：\(error.localizedDescription)"
                }
            }
        }
    }

    func swapOriginAndDestination(userWGS84: CLLocationCoordinate2D?) {
        guard let dest = destinationPlace else { return }
        let previousOrigin = originPlace
        if let orig = previousOrigin {
            originPlace = dest
            destinationPlace = orig
        } else if let userWGS = userWGS84 {
            let userMapCoord = ChinaCoordTransform.mapCoordinate(fromWGS84: userWGS)
            originPlace = dest
            destinationPlace = PlannedPlace(name: "我的位置", subtitle: "", coordinate: userMapCoord)
        }
        calculateRoutes(userWGS84: userWGS84)
    }

    func clearPlan() {
        routeTask?.cancel()
        originPlace = nil
        destinationPlace = nil
        routeOptions = []
        selectedRouteIndex = 0
        routeErrorMessage = nil
        isCalculatingRoutes = false
    }

    private static func makePlace(from item: MKMapItem) -> PlannedPlace? {
        let coord = item.placemark.coordinate
        guard CLLocationCoordinate2DIsValid(coord) else { return nil }
        let name = item.name ?? item.placemark.name ?? "未知地点"
        let parts = [
            item.placemark.locality,
            item.placemark.subLocality,
            item.placemark.thoroughfare,
            item.placemark.subThoroughfare
        ].compactMap { $0 }.filter { !$0.isEmpty }
        let subtitle = parts.joined()
        return PlannedPlace(name: name, subtitle: subtitle, coordinate: coord)
    }
}

private final class CompleterDelegateProxy: NSObject, MKLocalSearchCompleterDelegate {
    var onResults: (([MKLocalSearchCompletion]) -> Void)?

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        onResults?(completer.results)
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        onResults?([])
    }
}
