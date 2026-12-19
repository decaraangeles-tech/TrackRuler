import SwiftData
import SwiftUI

struct FootprintTabView: View {
    @Environment(ThemeManager.self) private var theme
    @Query(sort: \TrackRecord.startDate, order: .reverse) private var tracks: [TrackRecord]

    @State private var mapStyle: MapStyleOption = .standard
    @State private var selectedTrackID: UUID?
    @State private var fitAllTrigger: Int = 0
    @State private var detailTrack: TrackRecord?
    @State private var showThemeSheet: Bool = false

    private var entries: [FootprintTrackEntry] {
        tracks.compactMap { record in
            let pts = record.decodedPoints()
            guard pts.count >= 2 else { return nil }
            return FootprintTrackEntry(
                id: record.id,
                title: record.title,
                mode: record.activityMode,
                points: pts
            )
        }
    }

    private var selectedTrack: TrackRecord? {
        guard let id = selectedTrackID else { return nil }
        return tracks.first(where: { $0.id == id })
    }

    private var totalDistance: Double {
        tracks.reduce(0) { $0 + $1.totalDistance }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                if entries.isEmpty {
                    ContentUnavailableView(
                        "足迹地图尚为空白",
                        systemImage: "leaf",
                        description: Text("每天自动记录的路线都会慢慢汇聚在这张地图上。")
                    )
                    .background(theme.pageBackground)
                } else {
                    FootprintMapView(
                        entries: entries,
                        selectedTrackID: selectedTrackID,
                        mapStyle: mapStyle,
                        showMapPOIs: theme.showMapPOIs,
                        appearanceMode: theme.appearanceMode,
                        fitAllTrigger: fitAllTrigger,
                        onSelectTrackID: { hitID in
                            withAnimation(.snappy) {
                                selectedTrackID = hitID
                            }
                        }
                    )
                    .ignoresSafeArea(edges: .top)
                }

                VStack {
                    topBar
                    Spacer()
                    if let selected = selectedTrack {
                        selectedPreviewCard(selected)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 14)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $detailTrack) { record in
                TrackDetailView(record: record)
            }
            .sheet(isPresented: $showThemeSheet) {
                ThemePickerSheet(theme: theme)
            }
        }
    }

    private var topBar: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("一生足迹")
                    .font(.headline.weight(.semibold))
                Text("共 \(entries.count) 条轨迹 · 累计 \(TrackFormatters.distance(totalDistance))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(theme.hairline, lineWidth: 1))
            .shadow(color: .black.opacity(0.06), radius: 8, y: 2)

            Spacer()

            VStack(spacing: 8) {
                Button {
                    showThemeSheet = true
                } label: {
                    iconCircle("paintpalette.fill", tint: theme.accent)
                }
                .buttonStyle(.plain)

                Menu {
                    Picker("地图样式", selection: $mapStyle) {
                        ForEach(MapStyleOption.allCases) { style in
                            Label(style.displayName, systemImage: style.systemImage).tag(style)
                        }
                    }
                    Divider()
                    Button {
                        theme.showMapPOIs.toggle()
                    } label: {
                        Label(
                            theme.showMapPOIs ? "隐藏地图详细地名" : "显示地图详细地名",
                            systemImage: theme.showMapPOIs ? "eye.slash" : "eye"
                        )
                    }
                } label: {
                    iconCircle("map")
                }

                Button {
                    selectedTrackID = nil
                    fitAllTrigger += 1
                } label: {
                    iconCircle("arrow.up.left.and.arrow.down.right")
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func iconCircle(_ systemName: String, tint: Color? = nil) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(tint ?? .primary)
            .frame(width: 40, height: 40)
            .background(.ultraThinMaterial, in: Circle())
            .overlay(Circle().stroke(theme.hairline, lineWidth: 1))
            .shadow(color: .black.opacity(0.06), radius: 5, y: 2)
    }

    private func selectedPreviewCard(_ record: TrackRecord) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(record.activityMode.displayName, systemImage: record.activityMode.systemImage)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(theme.accent, in: Capsule())

                Text(TrackFormatters.shortDateTime(record.startDate))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Spacer()

                Button {
                    withAnimation { selectedTrackID = nil }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
            }

            HStack(alignment: .firstTextBaseline) {
                Text(record.title)
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                Text(TrackFormatters.distance(record.totalDistance))
                    .font(.title3.monospacedDigit().bold())
                    .foregroundStyle(theme.accent)
            }

            HStack {
                let places = record.decodedPlaces()
                if !places.isEmpty {
                    Text(places.map(\.name).joined(separator: " → "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text("时长 \(TrackFormatters.duration(record.movingDuration))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    detailTrack = record
                } label: {
                    HStack(spacing: 4) {
                        Text("详情与测距")
                        Image(systemName: "chevron.right")
                    }
                    .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(theme.accent)
                .controlSize(.small)
            }
        }
        .padding(16)
        .background(theme.cardBackground.opacity(0.96), in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(theme.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.08), radius: 12, y: 4)
    }
}
