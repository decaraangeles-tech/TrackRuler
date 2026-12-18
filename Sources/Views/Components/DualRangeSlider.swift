import SwiftUI

/// Smooth dual-handle range slider synced with the map's A / B distance anchors.
struct DualRangeSlider: View {
    @Binding var lowerValue: Double
    @Binding var upperValue: Double
    let totalRange: ClosedRange<Double>
    var onEditingChanged: (() -> Void)?

    private let thumbSize: CGFloat = 28

    var body: some View {
        GeometryReader { geo in
            let trackWidth = max(1, geo.size.width - thumbSize)
            let span = max(1e-6, totalRange.upperBound - totalRange.lowerBound)
            let lowRatio = min(1, max(0, (lowerValue - totalRange.lowerBound) / span))
            let highRatio = min(1, max(0, (upperValue - totalRange.lowerBound) / span))

            let lowX = lowRatio * trackWidth
            let highX = highRatio * trackWidth
            let minX = min(lowX, highX)
            let maxX = max(lowX, highX)

            ZStack(alignment: .leading) {
                // Background rail
                Capsule()
                    .fill(Color.secondary.opacity(0.22))
                    .frame(height: 6)
                    .padding(.horizontal, thumbSize / 2)

                // Selected A <-> B range rail
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [Color.blue, Color.orange],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(6, maxX - minX), height: 6)
                    .offset(x: minX + thumbSize / 2)

                // Thumb A
                thumbBadge(letter: "A", color: .blue)
                    .offset(x: lowX)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let clampedX = min(max(0, value.location.x - thumbSize / 2), trackWidth)
                                lowerValue = totalRange.lowerBound + Double(clampedX / trackWidth) * span
                                onEditingChanged?()
                            }
                    )

                // Thumb B
                thumbBadge(letter: "B", color: .orange)
                    .offset(x: highX)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let clampedX = min(max(0, value.location.x - thumbSize / 2), trackWidth)
                                upperValue = totalRange.lowerBound + Double(clampedX / trackWidth) * span
                                onEditingChanged?()
                            }
                    )
            }
            .frame(height: thumbSize + 6)
        }
        .frame(height: thumbSize + 6)
    }

    private func thumbBadge(letter: String, color: Color) -> some View {
        ZStack {
            Circle()
                .fill(Color.white)
                .frame(width: thumbSize, height: thumbSize)
                .shadow(color: .black.opacity(0.22), radius: 3, y: 1.5)
            Circle()
                .fill(color)
                .frame(width: thumbSize - 5, height: thumbSize - 5)
            Text(letter)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
        }
    }
}
