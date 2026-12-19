import Charts
import SwiftUI

enum ChartMetricKind: String, CaseIterable, Identifiable {
    case speed = "速度"
    case elevation = "海拔"

    var id: String { rawValue }
}

private struct ChartSample: Identifiable {
    let id: Int
    let distanceKm: Double
    let speedKmh: Double
    let altitude: Double
}

struct ElevationSpeedChartView: View {
    @Environment(ThemeManager.self) private var theme
    let points: [TrackPoint]
    let activityMode: ActivityMode
    let anchorA: RouteAnchor?
    let anchorB: RouteAnchor?
    @Binding var cursorAnchor: RouteAnchor?

    @State private var metricKind: ChartMetricKind = .speed

    private var samples: [ChartSample] {
        guard !points.isEmpty else { return [] }
        let step = max(1, points.count / 180)
        var result: [ChartSample] = []
        var idx = 0
        while idx < points.count {
            let p = points[idx]
            result.append(
                ChartSample(
                    id: idx,
                    distanceKm: p.cumulativeDistance / 1000.0,
                    speedKmh: p.speed * 3.6,
                    altitude: p.altitude
                )
            )
            idx += step
        }
        if let last = points.last, result.last?.id != points.count - 1 {
            result.append(
                ChartSample(
                    id: points.count - 1,
                    distanceKm: last.cumulativeDistance / 1000.0,
                    speedKmh: last.speed * 3.6,
                    altitude: last.altitude
                )
            )
        }
        return result
    }

    private var totalDistanceKm: Double {
        max(0.01, (points.last?.cumulativeDistance ?? 0) / 1000.0)
    }

    private var selectedKmRange: (Double, Double)? {
        guard let a = anchorA, let b = anchorB else { return nil }
        let lo = min(a.cumulativeDistance, b.cumulativeDistance) / 1000.0
        let hi = max(a.cumulativeDistance, b.cumulativeDistance) / 1000.0
        return (lo, hi)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("速度与海拔曲线", systemImage: "waveform.path.ecg")
                    .font(.subheadline.weight(.semibold))

                Spacer()

                Picker("曲线类型", selection: $metricKind) {
                    ForEach(ChartMetricKind.allCases) { kind in
                        Text(kind.rawValue).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 124)
            }

            if let cursor = cursorAnchor {
                HStack(spacing: 12) {
                    Text("位置 \(TrackFormatters.distance(cursor.cumulativeDistance))")
                        .font(.caption.monospacedDigit().bold())
                        .foregroundStyle(theme.accent)
                    Text("速度 \(TrackFormatters.speedOrPace(speedMps: cursor.speed, mode: activityMode))")
                        .font(.caption.monospacedDigit())
                    Text("海拔 \(TrackFormatters.elevation(cursor.altitude))")
                        .font(.caption.monospacedDigit())
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(theme.subtleSurface, in: Capsule())
            } else {
                Text("左右滑动曲线，可在地图上同步定位对应位置")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            let lineColor = (metricKind == .speed) ? theme.accent : FreshPalette.sky

            Chart {
                if let range = selectedKmRange {
                    RectangleMark(
                        xStart: .value("起点", range.0),
                        xEnd: .value("终点", range.1)
                    )
                    .foregroundStyle(theme.accent.opacity(0.14))
                }

                ForEach(samples) { item in
                    let yVal = (metricKind == .speed) ? item.speedKmh : item.altitude
                    AreaMark(
                        x: .value("距离 (km)", item.distanceKm),
                        y: .value(metricKind.rawValue, yVal)
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: [lineColor.opacity(0.28), lineColor.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .interpolationMethod(.catmullRom)

                    LineMark(
                        x: .value("距离 (km)", item.distanceKm),
                        y: .value(metricKind.rawValue, yVal)
                    )
                    .foregroundStyle(lineColor)
                    .lineStyle(StrokeStyle(lineWidth: 2.2))
                    .interpolationMethod(.catmullRom)
                }

                if let a = anchorA {
                    RuleMark(x: .value("A", a.cumulativeDistance / 1000.0))
                        .foregroundStyle(theme.accent)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                }
                if let b = anchorB {
                    RuleMark(x: .value("B", b.cumulativeDistance / 1000.0))
                        .foregroundStyle(FreshPalette.apricot)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                }
                if let cursor = cursorAnchor {
                    RuleMark(x: .value("当前", cursor.cumulativeDistance / 1000.0))
                        .foregroundStyle(theme.accent)
                        .lineStyle(StrokeStyle(lineWidth: 1.8))
                }
            }
            .chartXScale(domain: 0...totalDistanceKm)
            .chartXAxisLabel("距离 (km)", alignment: .trailing)
            .chartYAxisLabel(metricKind == .speed ? "km/h" : "m")
            .chartOverlay { proxy in
                GeometryReader { geo in
                    Rectangle()
                        .fill(.clear)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    guard let plotFrame = proxy.plotFrame else { return }
                                    let frame = geo[plotFrame]
                                    let relX = value.location.x - frame.origin.x
                                    guard relX >= 0, relX <= frame.width else { return }
                                    if let kmValue: Double = proxy.value(atX: relX) {
                                        cursorAnchor = RouteMath.anchor(
                                            atDistance: max(0, kmValue * 1000.0),
                                            in: points
                                        )
                                    }
                                }
                                .onEnded { _ in
                                    cursorAnchor = nil
                                }
                        )
                }
            }
            .frame(height: 170)
        }
        .padding(16)
        .background(theme.cardBackground, in: RoundedRectangle(cornerRadius: 20))
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .stroke(theme.hairline, lineWidth: 1)
        )
    }
}
