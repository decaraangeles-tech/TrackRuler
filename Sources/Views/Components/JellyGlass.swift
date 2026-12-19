import SwiftUI

// MARK: - Liquid Jelly Glass Card Surface (半透明果冻玻璃质感)

struct JellyGlassModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let theme: ThemeManager
    let cornerRadius: CGFloat
    let tintStrength: Double

    func body(content: Content) -> some View {
        let isDark = colorScheme == .dark
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        content
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)

                    // Soft tinted jelly body
                    shape.fill(
                        LinearGradient(
                            colors: [
                                (isDark ? Color.white.opacity(0.09) : Color.white.opacity(0.46)),
                                theme.accent.opacity(isDark ? tintStrength * 0.9 : tintStrength),
                                (isDark ? Color.black.opacity(0.14) : Color.white.opacity(0.24))
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                    // Glossy jelly top sheen highlight
                    shape.fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isDark ? 0.14 : 0.42),
                                Color.white.opacity(0.0)
                            ],
                            startPoint: .top,
                            endPoint: .center
                        )
                    )
                }
            }
            .overlay {
                // Specular glass rim highlight
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(isDark ? 0.34 : 0.88),
                            theme.accent.opacity(isDark ? 0.22 : 0.20),
                            Color.white.opacity(isDark ? 0.12 : 0.55)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.25
                )
            }
            .shadow(
                color: theme.accent.opacity(isDark ? 0.16 : 0.12),
                radius: 16,
                x: 0,
                y: 8
            )
            .shadow(
                color: Color.black.opacity(isDark ? 0.28 : 0.06),
                radius: 6,
                x: 0,
                y: 2
            )
    }
}

struct JellyCapsuleModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let theme: ThemeManager
    let active: Bool

    func body(content: Content) -> some View {
        let isDark = colorScheme == .dark
        content
            .background {
                if active {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [theme.accent, theme.accent.opacity(0.80)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay(
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [Color.white.opacity(0.32), Color.clear],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                        )
                } else {
                    ZStack {
                        Capsule().fill(.ultraThinMaterial)
                        Capsule().fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(isDark ? 0.10 : 0.52),
                                    theme.accent.opacity(isDark ? 0.08 : 0.06)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    }
                }
            }
            .overlay {
                Capsule().strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(active ? 0.55 : (isDark ? 0.32 : 0.88)),
                            theme.accent.opacity(active ? 0.25 : 0.18)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.15
                )
            }
            .shadow(
                color: (active ? theme.accent : Color.black).opacity(active ? 0.26 : 0.08),
                radius: active ? 10 : 7,
                y: 3
            )
    }
}

struct JellyCircleModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let theme: ThemeManager
    let active: Bool

    func body(content: Content) -> some View {
        let isDark = colorScheme == .dark
        content
            .background {
                if active {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [theme.accent, theme.accent.opacity(0.80)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay(
                            Circle().fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.35), Color.clear],
                                    startPoint: .top,
                                    endPoint: .center
                                )
                            )
                        )
                } else {
                    ZStack {
                        Circle().fill(.ultraThinMaterial)
                        Circle().fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(isDark ? 0.12 : 0.56),
                                    theme.accent.opacity(isDark ? 0.08 : 0.06)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    }
                }
            }
            .overlay {
                Circle().strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(active ? 0.58 : (isDark ? 0.34 : 0.88)),
                            theme.accent.opacity(active ? 0.20 : 0.18)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.15
                )
            }
            .shadow(
                color: (active ? theme.accent : Color.black).opacity(active ? 0.28 : 0.08),
                radius: 8,
                y: 3
            )
    }
}

struct JellyInnerWellModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let theme: ThemeManager
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let isDark = colorScheme == .dark
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background {
                shape.fill(
                    LinearGradient(
                        colors: [
                            isDark ? Color.white.opacity(0.09) : Color.white.opacity(0.54),
                            theme.accent.opacity(isDark ? 0.12 : 0.08)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            }
            .overlay {
                shape.strokeBorder(
                    Color.white.opacity(isDark ? 0.15 : 0.65),
                    lineWidth: 0.9
                )
            }
    }
}

// MARK: - Juicy Bouncy Jelly Press Button Style

struct JellyPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(
                x: configuration.isPressed ? 0.96 : 1.0,
                y: configuration.isPressed ? 0.93 : 1.0
            )
            .opacity(configuration.isPressed ? 0.92 : 1.0)
            .animation(
                .spring(response: 0.32, dampingFraction: 0.48, blendDuration: 0.08),
                value: configuration.isPressed
            )
    }
}

// MARK: - View Convenience Extensions

extension View {
    func jellyGlass(theme: ThemeManager, cornerRadius: CGFloat = 26, tintStrength: Double = 0.09) -> some View {
        modifier(JellyGlassModifier(theme: theme, cornerRadius: cornerRadius, tintStrength: tintStrength))
    }

    func jellyCapsule(theme: ThemeManager, active: Bool = false) -> some View {
        modifier(JellyCapsuleModifier(theme: theme, active: active))
    }

    func jellyCircle(theme: ThemeManager, active: Bool = false) -> some View {
        modifier(JellyCircleModifier(theme: theme, active: active))
    }

    func jellyInnerWell(theme: ThemeManager, cornerRadius: CGFloat = 15) -> some View {
        modifier(JellyInnerWellModifier(theme: theme, cornerRadius: cornerRadius))
    }
}
