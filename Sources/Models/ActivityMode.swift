import CoreLocation
import SwiftUI
import UIKit

enum ActivityMode: String, Codable, CaseIterable, Identifiable {
    case daily
    case walking
    case running
    case cycling
    case driving

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .daily: return "每日自动"
        case .walking: return "步行"
        case .running: return "跑步"
        case .cycling: return "骑行"
        case .driving: return "驾车"
        }
    }

    var systemImage: String {
        switch self {
        case .daily: return "leaf.fill"
        case .walking: return "figure.walk"
        case .running: return "figure.run"
        case .cycling: return "bicycle"
        case .driving: return "car.fill"
        }
    }

    var usesPace: Bool {
        switch self {
        case .walking, .running: return true
        case .daily, .cycling, .driving: return false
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
        case .daily: return FreshPalette.sage
        case .walking: return Color(red: 0.28, green: 0.70, blue: 0.56)
        case .running: return FreshPalette.apricot
        case .cycling: return FreshPalette.sky
        case .driving: return FreshPalette.lavender
        }
    }

    var uiColor: UIColor {
        switch self {
        case .daily: return UIColor(red: 0.25, green: 0.67, blue: 0.54, alpha: 1)
        case .walking: return UIColor(red: 0.28, green: 0.70, blue: 0.56, alpha: 1)
        case .running: return UIColor(red: 0.92, green: 0.50, blue: 0.34, alpha: 1)
        case .cycling: return UIColor(red: 0.29, green: 0.61, blue: 0.89, alpha: 1)
        case .driving: return UIColor(red: 0.52, green: 0.45, blue: 0.86, alpha: 1)
        }
    }

    /// Minimum displacement (meters) required to treat motion as real movement rather than GPS drift.
    var minStepMeters: Double {
        switch self {
        case .daily: return 5.0
        case .walking: return 2.5
        case .running: return 3.0
        case .cycling: return 4.0
        case .driving: return 6.0
        }
    }

    /// Upper bound of plausible speed (m/s) to discard sudden GPS teleport spikes.
    var maxPlausibleSpeed: Double {
        switch self {
        case .daily: return 60.0     // Covers walking, cycling, bus, train, car seamlessly
        case .walking: return 4.8    // ~17.3 km/h
        case .running: return 9.5    // ~34.2 km/h
        case .cycling: return 26.0   // ~93.6 km/h
        case .driving: return 58.0   // ~208.8 km/h
        }
    }

    /// Below this speed (m/s), auto-pause countdown begins.
    var autoPauseSpeedThreshold: Double {
        switch self {
        case .daily: return 0.45
        case .walking: return 0.35
        case .running: return 0.55
        case .cycling: return 0.85
        case .driving: return 1.10
        }
    }

    /// Speed color gradient range (m/s): slow (mint) -> mid (amber) -> fast (coral).
    var speedGradientBounds: (low: Double, high: Double) {
        switch self {
        case .daily: return (1.0, 15.0)
        case .walking: return (0.6, 2.2)
        case .running: return (1.8, 4.8)
        case .cycling: return (3.5, 11.0)
        case .driving: return (5.0, 28.0)
        }
    }

    var clActivityType: CLActivityType {
        switch self {
        case .daily:
            return .other
        case .walking, .running, .cycling:
            return .fitness
        case .driving:
            return .automotiveNavigation
        }
    }
}
