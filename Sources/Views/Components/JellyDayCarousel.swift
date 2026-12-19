import SwiftUI
import UIKit

/// Horizontal jelly-physics day card deck where the previous day's translucent glass edge visibly peeks out on the LEFT,
/// and swiping/tapping flips between days with elastic Q-bouncy jelly motion.
struct JellyDayCarousel<CardContent: View>: View {
    @Environment(ThemeManager.self) private var theme
    let selectedDayOffset: Int
    let onSwitchDay: (Int) -> Void
    @ViewBuilder let cardBuilder: (Int) -> CardContent

    @State private var containerWidth: CGFloat = UIScreen.main.bounds.width
    @State private var dragOffset: CGFloat = 0
    @State private var jellySquash: CGFloat = 0

    private let cardSpacing: CGFloat = 12
    private let leftPeekVisible: CGFloat = 18

    var body: some View {
        let cardWidth = max(260, containerWidth - 42)
        let step = cardWidth + cardSpacing
        // Shift active card slightly right so previous day's glossy glass border peeks out cleanly on the LEFT
        let activeCenterShift: CGFloat = (selectedDayOffset == 0) ? 7 : 0
        let dragProgress = min(1.0, max(-1.0, dragOffset / step))
        let stretchX = 1.0 + min(0.045, abs(dragOffset) / 1400.0) + jellySquash * 0.032
        let squashY = 1.0 - min(0.025, abs(dragOffset) / 2100.0) - jellySquash * 0.024

        ZStack {
            // LEFT PEEKING CARD: Previous Day (selectedDayOffset - 1)
            let prevScale = 0.91 + 0.09 * max(0, dragProgress)
            let prevOpacity = 0.78 + 0.22 * max(0, dragProgress)
            cardBuilder(selectedDayOffset - 1)
                .frame(width: cardWidth)
                .scaleEffect(prevScale)
                .opacity(prevOpacity)
                .rotation3DEffect(
                    .degrees(Double(7.0 * (1.0 - max(0, dragProgress)))),
                    axis: (x: 0, y: 1, z: 0),
                    perspective: 0.45
                )
                .offset(x: activeCenterShift - step + dragOffset)
                .contentShape(Rectangle())
                .onTapGesture {
                    triggerJellyFlip(to: selectedDayOffset - 1)
                }

            // RIGHT PEEKING CARD: Next Day (only when browsing past days)
            if selectedDayOffset < 0 {
                let nextScale = 0.91 + 0.09 * max(0, -dragProgress)
                let nextOpacity = 0.78 + 0.22 * max(0, -dragProgress)
                cardBuilder(selectedDayOffset + 1)
                    .frame(width: cardWidth)
                    .scaleEffect(nextScale)
                    .opacity(nextOpacity)
                    .rotation3DEffect(
                        .degrees(Double(-7.0 * (1.0 - max(0, -dragProgress)))),
                        axis: (x: 0, y: 1, z: 0),
                        perspective: 0.45
                    )
                    .offset(x: activeCenterShift + step + dragOffset)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        triggerJellyFlip(to: selectedDayOffset + 1)
                    }
            }

            // ACTIVE CENTER CARD: Current Viewed Day
            cardBuilder(selectedDayOffset)
                .frame(width: cardWidth)
                .scaleEffect(x: stretchX, y: squashY)
                .rotation3DEffect(
                    .degrees(Double(-dragProgress * 8.0)),
                    axis: (x: 0, y: 1, z: 0),
                    perspective: 0.48
                )
                .offset(x: activeCenterShift + dragOffset)
                .zIndex(2)
        }
        .frame(maxWidth: .infinity)
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { containerWidth = geo.size.width }
                    .onChange(of: geo.size.width) { _, newWidth in
                        if newWidth > 100 { containerWidth = newWidth }
                    }
            }
        )
        .highPriorityGesture(
            DragGesture(minimumDistance: 18)
                .onChanged { value in
                    guard abs(value.translation.width) > abs(value.translation.height) * 0.9 else { return }
                    let rawX = value.translation.width
                    // Slight rubber-band resistance if dragging left on Today (past future)
                    if selectedDayOffset == 0 && rawX < 0 {
                        dragOffset = rawX * 0.42
                    } else {
                        dragOffset = rawX * 0.92
                    }
                }
                .onEnded { value in
                    let dx = value.translation.width
                    let predictedDx = value.predictedEndTranslation.width
                    guard abs(dx) > abs(value.translation.height) * 0.7 else {
                        snapBackWithJelly()
                        return
                    }

                    if dx > 52 || predictedDx > 110 {
                        // Pulling the left peeking previous day into center!
                        triggerJellyFlip(to: selectedDayOffset - 1)
                    } else if dx < -52 || predictedDx < -110 {
                        if selectedDayOffset < 0 {
                            // Pulling the right peeking next day back toward Today
                            triggerJellyFlip(to: min(0, selectedDayOffset + 1))
                        } else {
                            // Even on Today, a decisive left swipe smoothly flips to Yesterday too!
                            triggerJellyFlip(to: selectedDayOffset - 1)
                        }
                    } else {
                        snapBackWithJelly()
                    }
                }
        )
    }

    private func triggerJellyFlip(to newOffset: Int) {
        let clamped = min(0, newOffset)
        guard clamped != selectedDayOffset else {
            snapBackWithJelly()
            return
        }

        let isGoingEarlier = clamped < selectedDayOffset
        let generator = UIImpactFeedbackGenerator(style: .soft)
        generator.impactOccurred()

        // Animate card transition with juicy low-damping jelly spring + brief elastic wobble
        withAnimation(.spring(response: 0.48, dampingFraction: 0.56, blendDuration: 0.1)) {
            onSwitchDay(clamped)
            dragOffset = 0
            jellySquash = isGoingEarlier ? 1.0 : -1.0
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
            withAnimation(.spring(response: 0.44, dampingFraction: 0.45, blendDuration: 0.1)) {
                jellySquash = 0
            }
        }
    }

    private func snapBackWithJelly() {
        withAnimation(.spring(response: 0.45, dampingFraction: 0.52, blendDuration: 0.1)) {
            dragOffset = 0
            jellySquash = 0
        }
    }
}
