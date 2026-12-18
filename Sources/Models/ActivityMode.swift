import CoreLocation
import SwiftUI
import UIKit

enum ActivityMode: String, Codable, CaseIterable, Identifiable {
    case walking
    case running
    case cycling
    case driving

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .walking: return "步行"
        case .running: return "跑步"
        case .cycling: return "骑行"
        case .driving: return "驾车"
        }
    }

    var systemImage: String {
        switch self {
        case .walking: return "figure.walk"
        case .running: return "figure.run"
        case .cycling: return "bicycle"
        case .driving: return "car.fill"
        }
    }

    var usesPace: Bool {
        switch self {
        case .walking, .running: return true
        case .cycling, .driving: return false
        }
    }

    var speedMetricTitle: String {
        usesPace ? "平均配速" : "平均时速"
    }

    var currentSpeedTitle: String {
        usesPace ? "实时配速" : "当前时速"
    }

    var tintColor: Color {
        switch self {
        case .walking: return Color(red: 0.06, green: 0.72, blue: 0.51)
        case .running: return Color(red: 0.96, green: 0.45, blue: 0.14)
        case .cycling: return Color(red: 0.04, green: 0.52, blue: 0.96)
        case .driving: return Color(red: 0.49, green: 0.36, blue: 0.96)
        }
    }

    var uiColor: UIColor {
        switch self {
        case .walking: return UIColor(red: 0.06, green: 0.72, blue: 0.51, alpha: 1)
        case .running: return UIColor(red: 0.96, green: 0.45, blue: 0.14, alpha: 1)
        case .cycling: return UIColor(red: 0.04, green: 0.52, blue: 0.96, alpha: 1)
        case .driving: return UIColor(red: 0.49, green: 0.36, blue: 0.96, alpha: 1)
        }
    }

    /// Minimum displacement (meters) required to treat motion as real movement rather than GPS drift.
    var minStepMeters: Double {
        switch self {
        case .walking: return 2.5
        case .running: return 3.0
        case .cycling: return 4.0
        case .driving: return 6.0
        }
    }

    /// Upper bound of plausible speed (m/s) to discard sudden GPS teleport spikes.
    var maxPlausibleSpeed: Double {
        switch self {
        case .walking: return 4.8    // ~17.3 km/h
        case .running: return 9.5    // ~34.2 km/h
        case .cycling: return 26.0   // ~93.6 km/h
        case .driving: return 58.0   // ~208.8 km/h
        }
    }

    /// Below this speed (m/s), auto-pause countdown begins.
    var autoPauseSpeedThreshold: Double {
        switch self {
        case .walking: return 0.35
        case .running: return 0.55
        case .cycling: return 0.85
        case .driving: return 1.10
        }
    }

    /// Speed color gradient range (m/s): slow (green) -> mid (yellow) -> fast (red).
    var speedGradientBounds: (low: Double, high: Double) {
        switch self {
        case .walking: return (0.6, 2.2)   // 2.2 ~ 8 km/h
        case .running: return (1.8, 4.8)   // 6.5 ~ 17.3 km/h
        case .cycling: return (3.5, 11.0)  // 12.6 ~ 40 km/h
        case .driving: return (5.0, 28.0)  // 18 ~ 100 km/h
        }
    }

    var clActivityType: CLActivityType {
        switch self {
        case .walking, .running, .cycling:
            return .fitness
        case .driving:
            return .automotiveNavigation
        }
    }
}
