import CoreLocation
import Foundation

/// Converts between raw GPS WGS-84 coordinates (CLLocationManager) and China's GCJ-02 map coordinates (MKMapView / AutoNavi).
enum ChinaCoordTransform {
    private static let a: Double = 6378245.0
    private static let ee: Double = 0.00669342162296594323

    /// Returns true if the coordinate lies outside Mainland China's GCJ-02 encryption region.
    static func isOutOfChina(_ coord: CLLocationCoordinate2D) -> Bool {
        if coord.longitude < 72.004 || coord.longitude > 137.8347 { return true }
        if coord.latitude < 0.8293 || coord.latitude > 55.8271 { return true }
        // Exclude Taiwan roughly
        if coord.latitude > 21.8 && coord.latitude < 25.4 && coord.longitude > 119.9 && coord.longitude < 122.1 {
            return true
        }
        return false
    }

    /// Converts WGS-84 (raw GPS) -> GCJ-02 (Apple MapKit China display space).
    static func wgs84ToGcj02(_ coord: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        guard !isOutOfChina(coord) else { return coord }
        let d = delta(lat: coord.latitude, lon: coord.longitude)
        return CLLocationCoordinate2D(
            latitude: coord.latitude + d.lat,
            longitude: coord.longitude + d.lon
        )
    }

    /// Converts GCJ-02 (Apple MapKit China display space) -> WGS-84 (iterative high-precision inverse, < 0.5m error).
    static func gcj02ToWgs84(_ coord: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        guard !isOutOfChina(coord) else { return coord }
        var wgsLat = coord.latitude
        var wgsLon = coord.longitude
        for _ in 0..<3 {
            let guessed = wgs84ToGcj02(CLLocationCoordinate2D(latitude: wgsLat, longitude: wgsLon))
            wgsLat += coord.latitude - guessed.latitude
            wgsLon += coord.longitude - guessed.longitude
        }
        return CLLocationCoordinate2D(latitude: wgsLat, longitude: wgsLon)
    }

    /// Convenience alias used at the MKMapView rendering boundary.
    static func mapCoordinate(fromWGS84 coord: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        wgs84ToGcj02(coord)
    }

    // MARK: - Krasovsky 1940 Offset Equations

    private static func delta(lat: Double, lon: Double) -> (lat: Double, lon: Double) {
        let dLat = transformLat(x: lon - 105.0, y: lat - 35.0)
        let dLon = transformLon(x: lon - 105.0, y: lat - 35.0)
        let radLat = lat / 180.0 * .pi
        var magic = sin(radLat)
        magic = 1.0 - ee * magic * magic
        let sqrtMagic = sqrt(magic)
        let mgLat = (dLat * 180.0) / ((a * (1.0 - ee)) / (magic * sqrtMagic) * .pi)
        let mgLon = (dLon * 180.0) / (a / sqrtMagic * cos(radLat) * .pi)
        return (mgLat, mgLon)
    }

    private static func transformLat(x: Double, y: Double) -> Double {
        var ret = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x))
        ret += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        ret += (20.0 * sin(y * .pi) + 40.0 * sin(y / 3.0 * .pi)) * 2.0 / 3.0
        ret += (160.0 * sin(y / 12.0 * .pi) + 320.0 * sin(y * .pi / 30.0)) * 2.0 / 3.0
        return ret
    }

    private static func transformLon(x: Double, y: Double) -> Double {
        var ret = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x))
        ret += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        ret += (20.0 * sin(x * .pi) + 40.0 * sin(x / 3.0 * .pi)) * 2.0 / 3.0
        ret += (150.0 * sin(x / 12.0 * .pi) + 300.0 * sin(x / 30.0 * .pi)) * 2.0 / 3.0
        return ret
    }
}
