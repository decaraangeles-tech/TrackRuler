import Foundation
import Observation
import SwiftUI
import UIKit

// MARK: - Day / Night Appearance Mode

enum AppAppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "白天"
        case .dark: return "黑夜"
        }
    }

    var systemImage: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max.fill"
        case .dark: return "moon.stars.fill"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var uiInterfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .system: return .unspecified
        case .light: return .light
        case .dark: return .dark
        }
    }
}

// MARK: - 6 Curated Fresh Minimalist Color Themes (多套小清新色彩主题)

enum AppColorTheme: String, CaseIterable, Identifiable {
    case mintSage
    case sakuraPink
    case seaSaltSky
    case warmApricot
    case taroLavender
    case creamMatcha

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .mintSage: return "薄荷青松"
        case .sakuraPink: return "樱花微粉"
        case .seaSaltSky: return "晴空海盐"
        case .warmApricot: return "暖杏桃子"
        case .taroLavender: return "香芋晚霞"
        case .creamMatcha: return "奶油抹茶"
        }
    }

    var swatchColor: Color {
        Color(uiColor: primaryLightUI)
    }

    var primaryLightUI: UIColor {
        switch self {
        case .mintSage: return UIColor(red: 0.25, green: 0.67, blue: 0.54, alpha: 1)
        case .sakuraPink: return UIColor(red: 0.89, green: 0.45, blue: 0.57, alpha: 1)
        case .seaSaltSky: return UIColor(red: 0.27, green: 0.59, blue: 0.87, alpha: 1)
        case .warmApricot: return UIColor(red: 0.90, green: 0.51, blue: 0.34, alpha: 1)
        case .taroLavender: return UIColor(red: 0.53, green: 0.45, blue: 0.86, alpha: 1)
        case .creamMatcha: return UIColor(red: 0.47, green: 0.63, blue: 0.37, alpha: 1)
        }
    }

    var primaryDarkUI: UIColor {
        switch self {
        case .mintSage: return UIColor(red: 0.41, green: 0.83, blue: 0.69, alpha: 1)
        case .sakuraPink: return UIColor(red: 0.96, green: 0.62, blue: 0.72, alpha: 1)
        case .seaSaltSky: return UIColor(red: 0.46, green: 0.76, blue: 0.96, alpha: 1)
        case .warmApricot: return UIColor(red: 0.96, green: 0.65, blue: 0.48, alpha: 1)
        case .taroLavender: return UIColor(red: 0.71, green: 0.64, blue: 0.97, alpha: 1)
        case .creamMatcha: return UIColor(red: 0.67, green: 0.82, blue: 0.54, alpha: 1)
        }
    }

    var secondaryAccentUI: UIColor {
        switch self {
        case .mintSage: return UIColor(red: 0.30, green: 0.64, blue: 0.78, alpha: 1)
        case .sakuraPink: return UIColor(red: 0.95, green: 0.62, blue: 0.58, alpha: 1)
        case .seaSaltSky: return UIColor(red: 0.32, green: 0.73, blue: 0.74, alpha: 1)
        case .warmApricot: return UIColor(red: 0.93, green: 0.67, blue: 0.41, alpha: 1)
        case .taroLavender: return UIColor(red: 0.75, green: 0.53, blue: 0.84, alpha: 1)
        case .creamMatcha: return UIColor(red: 0.66, green: 0.75, blue: 0.47, alpha: 1)
        }
    }

    var accent: Color {
        Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark ? primaryDarkUI : primaryLightUI
        })
    }

    var pageBackground: Color {
        Color(uiColor: UIColor { trait in
            if trait.userInterfaceStyle == .dark {
                switch self {
                case .mintSage: return UIColor(red: 0.067, green: 0.088, blue: 0.082, alpha: 1)
                case .sakuraPink: return UIColor(red: 0.095, green: 0.072, blue: 0.082, alpha: 1)
                case .seaSaltSky: return UIColor(red: 0.067, green: 0.082, blue: 0.102, alpha: 1)
                case .warmApricot: return UIColor(red: 0.096, green: 0.080, blue: 0.072, alpha: 1)
                case .taroLavender: return UIColor(red: 0.082, green: 0.075, blue: 0.106, alpha: 1)
                case .creamMatcha: return UIColor(red: 0.078, green: 0.090, blue: 0.072, alpha: 1)
                }
            } else {
                switch self {
                case .mintSage: return UIColor(red: 0.960, green: 0.974, blue: 0.962, alpha: 1)
                case .sakuraPink: return UIColor(red: 0.988, green: 0.962, blue: 0.968, alpha: 1)
                case .seaSaltSky: return UIColor(red: 0.955, green: 0.974, blue: 0.990, alpha: 1)
                case .warmApricot: return UIColor(red: 0.988, green: 0.968, blue: 0.952, alpha: 1)
                case .taroLavender: return UIColor(red: 0.968, green: 0.962, blue: 0.990, alpha: 1)
                case .creamMatcha: return UIColor(red: 0.970, green: 0.974, blue: 0.952, alpha: 1)
                }
            }
        })
    }

    var cardBackground: Color {
        Color(uiColor: UIColor { trait in
            if trait.userInterfaceStyle == .dark {
                switch self {
                case .mintSage: return UIColor(red: 0.110, green: 0.141, blue: 0.133, alpha: 1)
                case .sakuraPink: return UIColor(red: 0.145, green: 0.112, blue: 0.125, alpha: 1)
                case .seaSaltSky: return UIColor(red: 0.108, green: 0.132, blue: 0.160, alpha: 1)
                case .warmApricot: return UIColor(red: 0.148, green: 0.125, blue: 0.112, alpha: 1)
                case .taroLavender: return UIColor(red: 0.130, green: 0.120, blue: 0.162, alpha: 1)
                case .creamMatcha: return UIColor(red: 0.125, green: 0.142, blue: 0.115, alpha: 1)
                }
            } else {
                return UIColor(red: 1.0, green: 1.0, blue: 0.996, alpha: 1)
            }
        })
    }

    var subtleSurface: Color {
        Color(uiColor: UIColor { trait in
            if trait.userInterfaceStyle == .dark {
                return primaryDarkUI.withAlphaComponent(0.13)
            } else {
                return primaryLightUI.withAlphaComponent(0.09)
            }
        })
    }

    var hairline: Color {
        Color(uiColor: UIColor { trait in
            if trait.userInterfaceStyle == .dark {
                return primaryDarkUI.withAlphaComponent(0.16)
            } else {
                return primaryLightUI.withAlphaComponent(0.14)
            }
        })
    }

    var heroGradient: LinearGradient {
        LinearGradient(
            colors: [Color(uiColor: primaryLightUI), Color(uiColor: secondaryAccentUI)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

// MARK: - Custom Route Line Colors (路线颜色自由选)

enum RouteLineColor: String, CaseIterable, Identifiable {
    case followTheme
    case mint
    case coral
    case sky
    case sakura
    case lavender
    case amber
    case ink

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .followTheme: return "跟随主题"
        case .mint: return "薄荷绿"
        case .coral: return "珊瑚橙"
        case .sky: return "晴空蓝"
        case .sakura: return "樱花粉"
        case .lavender: return "薰衣草"
        case .amber: return "琥珀金"
        case .ink: return "暮色炭"
        }
    }

    func uiColor(theme: AppColorTheme) -> UIColor {
        switch self {
        case .followTheme: return theme.primaryLightUI
        case .mint: return UIColor(red: 0.22, green: 0.71, blue: 0.56, alpha: 1)
        case .coral: return UIColor(red: 0.95, green: 0.43, blue: 0.32, alpha: 1)
        case .sky: return UIColor(red: 0.22, green: 0.58, blue: 0.93, alpha: 1)
        case .sakura: return UIColor(red: 0.92, green: 0.44, blue: 0.62, alpha: 1)
        case .lavender: return UIColor(red: 0.54, green: 0.43, blue: 0.90, alpha: 1)
        case .amber: return UIColor(red: 0.92, green: 0.64, blue: 0.16, alpha: 1)
        case .ink: return UIColor(red: 0.22, green: 0.27, blue: 0.34, alpha: 1)
        }
    }

    func swatchColor(theme: AppColorTheme) -> Color {
        Color(uiColor: uiColor(theme: theme))
    }
}

// MARK: - Observable Global Theme & Map Preferences Manager

@Observable
final class ThemeManager {
    private static let appearanceKey = "trackruler.appearanceMode.v3"
    private static let colorThemeKey = "trackruler.colorTheme.v3"
    private static let routeColorKey = "trackruler.routeLineColor.v3"
    private static let showMapPOIsKey = "trackruler.showMapPOIs.v3"

    var appearanceMode: AppAppearanceMode {
        didSet { UserDefaults.standard.set(appearanceMode.rawValue, forKey: Self.appearanceKey) }
    }

    var colorTheme: AppColorTheme {
        didSet { UserDefaults.standard.set(colorTheme.rawValue, forKey: Self.colorThemeKey) }
    }

    var routeLineColor: RouteLineColor {
        didSet { UserDefaults.standard.set(routeLineColor.rawValue, forKey: Self.routeColorKey) }
    }

    /// Controls whether Apple Maps detailed place / POI labels are visible or hidden.
    var showMapPOIs: Bool {
        didSet { UserDefaults.standard.set(showMapPOIs, forKey: Self.showMapPOIsKey) }
    }

    init() {
        let defaults = UserDefaults.standard
        self.appearanceMode = AppAppearanceMode(rawValue: defaults.string(forKey: Self.appearanceKey) ?? "") ?? .light
        self.colorTheme = AppColorTheme(rawValue: defaults.string(forKey: Self.colorThemeKey) ?? "") ?? .mintSage
        self.routeLineColor = RouteLineColor(rawValue: defaults.string(forKey: Self.routeColorKey) ?? "") ?? .followTheme
        if defaults.object(forKey: Self.showMapPOIsKey) == nil {
            self.showMapPOIs = true
        } else {
            self.showMapPOIs = defaults.bool(forKey: Self.showMapPOIsKey)
        }
    }

    var accent: Color { colorTheme.accent }
    var pageBackground: Color { colorTheme.pageBackground }
    var cardBackground: Color { colorTheme.cardBackground }
    var subtleSurface: Color { colorTheme.subtleSurface }
    var hairline: Color { colorTheme.hairline }
    var heroGradient: LinearGradient { colorTheme.heroGradient }

    var resolvedRouteUIColor: UIColor {
        routeLineColor.uiColor(theme: colorTheme)
    }

    var resolvedRouteColor: Color {
        Color(uiColor: resolvedRouteUIColor)
    }
}

/// Static accent helper constants for secondary semantic tones.
enum FreshPalette {
    static let sage = Color(uiColor: UIColor(red: 0.25, green: 0.67, blue: 0.54, alpha: 1))
    static let sky = Color(uiColor: UIColor(red: 0.29, green: 0.61, blue: 0.89, alpha: 1))
    static let apricot = Color(uiColor: UIColor(red: 0.92, green: 0.50, blue: 0.34, alpha: 1))
    static let lavender = Color(uiColor: UIColor(red: 0.52, green: 0.45, blue: 0.86, alpha: 1))
}
